#!/usr/bin/env bash
# Post-install for Arch Linux + Hyprland: brings over the CachyOS automations the
# old system ran every day (Limine + snapper, btrfs upkeep, tuning, power glue).
#
# Run it on the booted Arch system as your normal user; sudo is called per step.
#   DRY_RUN=1   print what would change and touch nothing (sudo is never called)
#   PORTABLE=1  the system lives on a USB disk that boots other machines
#               (default: detected from the root disk's transport)
#   POWER_TOOLS=both|tuned-next|ryzen-klock   what sets the power mode (default: asks)
# Safe to run again: every step checks what is already in place.
# shellcheck disable=SC2001,SC2016  # the sed edits need regexes and write a literal $HOME into hyprland.lua
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DRY_RUN=${DRY_RUN:-0}
PORTABLE=${PORTABLE:-auto}

# shellcheck source=own-projects.sh
source "$HERE/own-projects.sh"
# shellcheck source=local-llm.sh
source "$HERE/local-llm.sh"

CACHYOS_KEY=F3B607488DB35A47
CACHYOS_MIRROR=https://mirror.cachyos.org/repo/x86_64/cachyos
# shortcut: file names pinned from the official cachyos-repo.sh (2026-12); on a 404, copy the new names from that script.
CACHYOS_PKGS=(cachyos-keyring-20240331-1-any.pkg.tar.zst cachyos-mirrorlist-27-1-any.pkg.tar.zst)
CACHYOS_INSTALLER=https://mirror.cachyos.org/cachyos-repo.tar.xz
# It runs as root and the mirror publishes no signature. This is the file of 2026-11-14, read before it was pinned.
CACHYOS_INSTALLER_SHA256=5b3ba76080b570d9935e10ace5ef16f43667289b08752b03333a6546f0910020
CMDLINE_EXTRAS=(nowatchdog amdgpu.ppfeaturemask=0xffffffff)   # watchdog off as on CachyOS; the mask lets LACT tune AMD GPUs

PACKAGES=(
    # snapshots and boot
    snapper snap-pac btrfs-progs btrfsmaintenance btrfs-assistant
    limine limine-mkinitcpio-hook limine-snapper-sync efibootmgr
    # tuning; cachyos-settings pulls zram-generator, ananicy-cpp and its rules
    cachyos-settings scx-scheds tuned tuned-ppd dmemcg-booster
    # mirrors and updates
    rate-mirrors cachyos-rate-mirrors cachy-update paru
    # power and GPU
    acpid lact
    # Hyprland session helpers: polkit agent, notifications, bar, launcher, lock/idle, screenshots
    hyprpolkitagent mako libnotify waybar wofi hyprlock hypridle
    grim slurp wl-clipboard brightnessctl playerctl qt5-wayland qt6-wayland kitty
    # shell and tools: fish is the login shell (see setup_shell), with the CachyOS fish config; impala is the wifi TUI
    fish cachyos-fish-config zenith impala
    # hanoip tooling: Pillow for its logo test, Tailscale to reach the phone (log in by hand)
    python-pillow tailscale firewalld
    # root window for agents (agent-root)
    tmux
    # AI agents (OpenCode: see install_opencode, which uses ripgrep), and what klock-harness needs to install
    # the rest: npx (npm) and uv, below; chromium is its browser
    claude-code claude-desktop nodejs npm chromium ripgrep
    # containers (docker.socket; the user stays out of the docker group, so docker needs sudo) and Python tools (uv)
    docker docker-compose uv
    # cargo builds token-eco (klock-harness), ryzen-klock, ideactl and lyks; rustup fetches stable for them
    rustup
    # secret scan of git history before a push
    gitleaks
    # the rest
    profile-sync-daemon base-devel git rsync dkms zenity jq ttf-jetbrains-mono-nerd
    # file manager for Super+E (replaces the Dolphin of the base install; see hypr_file_manager)
    nautilus
    # Super+B opens the default browser: xdg-settings finds it, gtk-launch starts it
    xdg-utils gtk3
    # sets the text size of X11 apps (see hypr_xwayland)
    xorg-xrdb
    # reads Hyprland's event socket for the listeners in files/home/.local/bin
    socat
    # partition editor; it runs as root, and xhost lets root open a window on Wayland.
    # It edits NTFS and FAT only through the tools of each one.
    gparted xorg-xhost ntfsprogs dosfstools mtools
    # keyring for saved passwords (Chromium browsers, Electron apps, Nautilus); the login screen's PAM unlocks it
    gnome-keyring seahorse
    # GTK3 theme that reads the same colours as GTK4 (gtk.css); Qt follows it through QT_QPA_PLATFORMTHEME=gtk3
    adw-gtk-theme
    # viewers for what the file manager opens: video and audio, images, PDF, archives, text and code
    vlc vlc-plugins-all loupe papers file-roller gnome-text-editor
)
SYSTEM_UNITS=(
    snapper-cleanup.timer limine-snapper-sync.service btrfs-scrub.timer btrfs-balance.timer
    ananicy-cpp.service scx.service tuned.service tuned-ppd.service acpid.service lid-unplugged.service
    lactd.service cachyos-rate-mirrors.timer systemd-oomd.service dmemcg-booster-system.service
    docker.socket
)
USER_UNITS=(psd.service arch-update.timer dmemcg-booster-user.service gnome-keyring-daemon.socket opencode.service)
SNAPPER_SETTINGS=(
    NUMBER_CLEANUP=yes NUMBER_MIN_AGE=1800 NUMBER_LIMIT=50 NUMBER_LIMIT_IMPORTANT=15
    TIMELINE_CREATE=no TIMELINE_CLEANUP=yes TIMELINE_MIN_AGE=1800
    TIMELINE_LIMIT_HOURLY=5 TIMELINE_LIMIT_DAILY=7 TIMELINE_LIMIT_WEEKLY=0
    TIMELINE_LIMIT_MONTHLY=0 TIMELINE_LIMIT_YEARLY=0
    SPACE_LIMIT=0.5 FREE_LIMIT=0.2 EMPTY_PRE_POST_CLEANUP=yes EMPTY_PRE_POST_MIN_AGE=1800
)

say()  { printf '\n==> %s\n' "$*"; }
warn() { printf 'WARN: %s\n' "$*" >&2; }
die()  { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

# run CMD...: execute it, or only print it under DRY_RUN.
run() {
    if [[ $DRY_RUN == 1 ]]; then printf '+ %s\n' "$*"; else "$@"; fi
}
sudo_run() { run sudo "$@"; }

# root_check CMD...: a read-only test as root, because the ESP is often mounted for root only (0700).
root_check() {
    if [[ $DRY_RUN == 1 ]]; then "$@"; else sudo "$@"; fi 2>/dev/null
}

# put_file SRC DEST MODE: install a root-owned file, keeping DEST.pre-migration once.
put_file() {
    local src=$1 dest=$2 mode=$3
    if root_check cmp -s "$src" "$dest"; then return 0; fi
    backup_once "$dest"
    sudo_run install -Dm"$mode" "$src" "$dest"
}

# backup_once FILE: copy FILE to FILE.pre-migration, unless there is no FILE or the copy exists.
backup_once() {
    if root_check test -e "$1" && ! root_check test -e "$1.pre-migration"; then sudo_run cp -a "$1" "$1.pre-migration"; fi
}

# write_root DEST MODE < content: like put_file, with the content on stdin.
write_root() {
    local dest=$1 mode=$2 tmp
    tmp=$(mktemp)
    cat > "$tmp"
    if [[ $DRY_RUN == 1 ]]; then
        printf '+ write %s:\n' "$dest"; sed 's/^/      /' "$tmp"
    else
        put_file "$tmp" "$dest" "$mode"
    fi
    rm -f "$tmp"
}

# verify_sha256 FILE SUM: stop unless FILE is the one that was reviewed.
verify_sha256() {
    if [[ $DRY_RUN == 1 ]]; then printf '+ check that the sha256 of %s is %s\n' "$1" "$2"; return 0; fi
    local got
    got=$(sha256sum "$1" | cut -d' ' -f1)
    [[ $got == "$2" ]] || die "$1 has sha256 $got, expected $2. If its publisher changed it, read the new file before updating the sum in post-install.sh"
}

# ---- pure helpers (covered by tests/test-post-install.sh) ----

# build_cmdline < /proc/cmdline: drop loader-only tokens, add CMDLINE_EXTRAS once.
build_cmdline() {
    local toks=() out=() t
    read -r -a toks || true
    for t in "${toks[@]}"; do
        case $t in BOOT_IMAGE=*|initrd=*) continue ;; esac
        out+=("$t")
    done
    for t in "${CMDLINE_EXTRAS[@]}"; do
        if [[ " ${out[*]} " != *" $t "* ]]; then out+=("$t"); fi
    done
    printf '%s\n' "${out[*]}"
}

# add_cachyos_repo < pacman.conf: put [cachyos] right after the [extra] section,
# so Arch's own builds win where both repos ship a package (pacman, mesa, python...).
add_cachyos_repo() {
    awk '
        function block() { print "[cachyos]"; print "Include = /etc/pacman.d/cachyos-mirrorlist"; print ""; done = 1 }
        /^\[/ && prev == "extra" && !done { block() }
        /^\[/ { prev = $0; gsub(/[][]/, "", prev) }
        { print }
        END { if (!done) { print ""; block() } }'
}

# kv_set KEY VALUE < conf: replace the first KEY= line (commented or not) or append it.
kv_set() {
    awk -v k="$1" -v v="$2" '
        !done && index($0, k "=") && $0 ~ ("^#?[[:space:]]*" k "=") { print k "=" v; done = 1; next }
        { print }
        END { if (!done) print k "=" v }'
}

# drop_flat_linux_entries < limine.conf: remove top-level entries written by hand
# ("/Name" with protocol: linux right under it). Entries made by limine-entry-tool
# are "/+Name" with "//" children, and other protocols (efi) stay.
drop_flat_linux_entries() {
    awk '
        function flush() { if (!(flat && linux)) printf "%s", blk; blk = ""; flat = 0; linux = 0 }
        /^\/[^\/]/ { flush(); flat = ($0 !~ /^\/\+/) }
        /^[[:space:]]*protocol:[[:space:]]*linux[[:space:]]*$/ { linux = 1 }
        { blk = blk $0 "\n" }
        END { flush() }'
}

# boot_refs < limine.conf: files the config loads, relative to the ESP, without "#hash".
boot_refs() {
    grep -o 'boot():/[^[:space:]#]*' | sed 's#^boot():/##' | LC_ALL=C sort -u
}

# add_compress < fstab: give btrfs mounts compress=zstd:1 (as on CachyOS) unless they set compress.
add_compress() {
    awk '
        /^[[:space:]]*#/ || NF < 4 { print; next }
        $3 == "btrfs" && $4 !~ /compress/ { $4 = $4 ",compress=zstd:1" }
        { print }'
}

# snapshot_path ROOT_FSROOT SNAPSHOTS_FSROOT: where snapper keeps root snapshots,
# from the top of the btrfs; a separate @snapshots mount wins over the nested default.
snapshot_path() {
    if [[ -n $2 ]]; then printf '%s\n' "$2"; else printf '%s/.snapshots\n' "${1%/}"; fi
}

# disk_transport DEV: usb, nvme, sata... of the disk under DEV (through LUKS and partitions).
disk_transport() {
    lsblk -nso TYPE,TRAN "$1" 2>/dev/null | awk '$1 == "disk" { print $2; exit }'
}

# ---- steps ----

preflight() {
    say "Checking the system"
    [[ $EUID -ne 0 ]] || die "run as your normal user; the script calls sudo itself"
    local id
    # shellcheck disable=SC1091
    id=$(. /etc/os-release && printf '%s' "$ID")
    if [[ $id != arch ]]; then
        [[ $DRY_RUN == 1 ]] || die "this is $id, not Arch Linux"
        warn "this is $id, not Arch Linux; continuing only because DRY_RUN=1"
    fi
    [[ $(findmnt -no FSTYPE /) == btrfs ]] || die "/ is not btrfs"

    ROOT_FSROOT=$(findmnt -no FSROOT /)
    case $ROOT_FSROOT in
        */.snapshots/*|*/@snapshots/*) die "booted from a snapshot ($ROOT_FSROOT); boot the main system first" ;;
    esac
    ROOT_DEV=$(findmnt -no SOURCE / | sed 's/\[.*//')
    ESP=$(findmnt -no TARGET /boot 2>/dev/null || findmnt -no TARGET /efi 2>/dev/null || true)
    [[ -n $ESP && $(findmnt -no FSTYPE "$ESP") == vfat ]] || die "no FAT32 ESP mounted on /boot or /efi"

    if [[ $PORTABLE == auto ]]; then
        if [[ $(disk_transport "$ROOT_DEV") == usb ]]; then PORTABLE=1; else PORTABLE=0; fi
    fi
    printf 'root %s (subvolume %s), ESP %s, portable=%s\n' "$ROOT_DEV" "$ROOT_FSROOT" "$ESP" "$PORTABLE"
}

# cleanup_cachyos_leftovers: delete the manual installer's copy in $HOME, but only once [cachyos]
# and its mirrorlist are in place, so the repos stay reachable without it.
cleanup_cachyos_leftovers() {
    local conf=${PACMAN_CONF:-/etc/pacman.conf}
    local mirrorlist=${CACHYOS_MIRRORLIST:-/etc/pacman.d/cachyos-mirrorlist}
    local p
    if ! grep -q '^\[cachyos\]' "$conf" || [[ ! -f $mirrorlist ]]; then
        echo "CachyOS repos not configured yet: leftovers in \$HOME kept"
        return 0
    fi
    for p in "${HOME:?}/cachyos-repo" "$HOME/cachyos-repo.tar.xz"; do
        if [[ -e $p ]]; then run rm -rf -- "$p"; echo "removed leftover $p"; fi
    done
}

setup_repos() {
    say "CachyOS repositories"
    if grep -q '^\[cachyos' /etc/pacman.conf; then
        echo "already in /etc/pacman.conf"
    elif [[ $PORTABLE == 1 ]]; then
        # Baseline [cachyos] only, below Arch's repos: no x86-64-v3 builds, so the disk still boots older CPUs.
        sudo_run pacman-key --recv-keys "$CACHYOS_KEY" --keyserver keyserver.ubuntu.com
        sudo_run pacman-key --lsign-key "$CACHYOS_KEY"
        sudo_run pacman -U --needed "${CACHYOS_PKGS[@]/#/$CACHYOS_MIRROR/}"
        local conf
        conf=$(add_cachyos_repo < /etc/pacman.conf)
        printf '%s\n' "$conf" | write_root /etc/pacman.conf 644
    else
        # Fixed machine: the official installer picks v3/v4/znver4 and swaps in CachyOS's pacman.
        local dir
        dir=$(mktemp -d)
        run curl -fsSL "$CACHYOS_INSTALLER" -o "$dir/cachyos-repo.tar.xz"
        verify_sha256 "$dir/cachyos-repo.tar.xz" "$CACHYOS_INSTALLER_SHA256"
        run tar -xJf "$dir/cachyos-repo.tar.xz" -C "$dir"
        if [[ $DRY_RUN == 1 ]]; then printf '+ (cd %s/cachyos-repo && sudo ./cachyos-repo.sh)\n' "$dir"
        else (cd "$dir/cachyos-repo" && sudo ./cachyos-repo.sh); fi
        rm -rf "$dir"
    fi
    sudo_run pacman -Syu
    cleanup_cachyos_leftovers
}

install_packages() {
    say "Packages"
    local pkgs=("${PACKAGES[@]}") k
    for k in linux linux-lts linux-zen linux-cachyos; do
        if pacman -Q "$k" &>/dev/null; then pkgs+=("$k-headers"); fi
    done
    # Not --noconfirm: tuned-ppd replaces power-profiles-daemon and pacman asks about it.
    sudo_run pacman -S --needed "${pkgs[@]}"
    # hyprpaper was dropped: the Hyprland background is set in hyprland.lua instead.
    if pacman -Q hyprpaper &>/dev/null; then sudo_run pacman -Rns --noconfirm hyprpaper; fi
    # -s also drops the KDE libraries Dolphin pulled in, which is wanted: no KDE apps here.
    if pacman -Q dolphin &>/dev/null; then sudo_run pacman -Rns --noconfirm dolphin; fi
}

setup_limine() {
    say "Limine: limine-mkinitcpio-hook takes over the boot entries"
    local conf=$ESP/limine.conf mid new
    mid=$(cat /etc/machine-id)
    backup_once "$conf"

    build_cmdline < /proc/cmdline | write_root /etc/kernel/cmdline 644
    local keys=("ESP_PATH=\"$ESP\"" 'BOOT_ORDER="*, *lts, *fallback, Snapshots"')
    # Portable: no boot entry in the host's NVRAM; Limine lives on EFI/BOOT/BOOTX64.EFI and is refreshed there.
    if [[ $PORTABLE == 1 ]]; then keys+=(SKIP_UEFI=yes ENABLE_LIMINE_FALLBACK=yes); fi
    conf_set /etc/default/limine "${keys[@]}"
    sudo_run limine-install
    sudo_run limine-update

    # The old hand-written entry boots /boot/vmlinuz-linux, which the hook no longer
    # updates: after the next kernel upgrade it would boot a kernel without modules.
    if [[ $DRY_RUN == 1 ]]; then
        echo "+ drop hand-written linux entries from $conf once the machine-id entry and its files exist"
        return 0
    fi
    new=$(sudo cat "$conf" | drop_flat_linux_entries)
    if ! grep -q "machine-id=$mid" <<<"$new"; then
        warn "no entry with machine-id=$mid in $conf; old entries kept, check limine-update's output"
        return 0
    fi
    local f missing=0
    while read -r f; do
        if ! sudo test -e "$ESP/$f"; then warn "$conf loads $f, which is not on the ESP"; missing=1; fi
    done < <(boot_refs <<<"$new")
    if [[ $missing == 1 ]]; then warn "old entries kept"; return 0; fi
    printf '%s\n' "$new" | write_root "$conf" 644
    retire_loader_confs
}

# retire_loader_confs: archinstall keeps limine.conf next to its loader, and Limine reads that one before
# $ESP/limine.conf. Its entry boots the kernel the hook no longer updates, so it steps aside.
retire_loader_confs() {
    local dir conf
    for dir in arch-limine limine BOOT; do
        conf=$ESP/EFI/$dir/limine.conf
        if root_check grep -qE '^[[:space:]]*protocol:[[:space:]]*linux' "$conf"; then
            sudo_run mv "$conf" "$conf.pre-migration"
            echo "old $conf kept as $conf.pre-migration; its loader now shows $ESP/limine.conf"
        fi
    done
}

# conf_set FILE KEY=VALUE...: set keys in a root-owned shell-style config.
conf_set() {
    local file=$1 content kv; shift
    if [[ $DRY_RUN == 1 ]]; then printf '+ set in %s: %s\n' "$file" "$*"; return 0; fi
    content=$(sudo cat "$file" 2>/dev/null || true)
    for kv in "$@"; do content=$(kv_set "${kv%%=*}" "${kv#*=}" <<<"$content"); done
    printf '%s\n' "$content" | write_root "$file" 644
}

setup_snapper() {
    say "Snapper: snapshots before and after every pacman run, shown in the Limine menu"
    local snap_fsroot snaps
    snap_fsroot=$(findmnt -no FSROOT /.snapshots 2>/dev/null || true)
    snaps=$(snapshot_path "$ROOT_FSROOT" "$snap_fsroot")
    if [[ -e /etc/snapper/configs/root ]]; then
        echo "snapper config 'root' already exists"
    elif [[ -n $snap_fsroot ]]; then
        # Separate @snapshots mount: create-config refuses an existing /.snapshots, so swap it out and back.
        sudo_run umount /.snapshots
        sudo_run rmdir /.snapshots
        sudo_run snapper -c root create-config /
        sudo_run btrfs subvolume delete /.snapshots
        sudo_run mkdir /.snapshots
        sudo_run mount /.snapshots
        sudo_run chmod 750 /.snapshots
    else
        sudo_run snapper -c root create-config /
    fi
    sudo_run snapper -c root set-config "${SNAPPER_SETTINGS[@]}"

    conf_set /etc/limine-snapper-sync.conf \
        "ROOT_SUBVOLUME_PATH=\"$ROOT_FSROOT\"" "ROOT_SNAPSHOTS_PATH=\"$snaps\"" \
        LIMIT_USAGE_PERCENT=85 MAX_SNAPSHOT_ENTRIES=8 RESTORE_METHOD=replace \
        SET_SNAPSHOT_AS_DEFAULT=no SNAPSHOT_FORMAT_CHOICE=2
}

setup_btrfs() {
    say "btrfs: compression in fstab (new writes only)"
    local tmp
    tmp=$(mktemp)
    add_compress < /etc/fstab > "$tmp"
    if cmp -s "$tmp" /etc/fstab; then
        echo "fstab already sets compress"
    elif findmnt --verify --tab-file "$tmp" >/dev/null 2>&1; then
        write_root /etc/fstab 644 < "$tmp"
    else
        warn "findmnt --verify rejects the new fstab; left unchanged"
    fi
    rm -f "$tmp"
}

install_glue() {
    say "Config files carried over from the old system"
    put_file "$HERE/files/etc/systemd/zram-generator.conf" /etc/systemd/zram-generator.conf 644
    remove_scx_loader
    put_file "$HERE/files/etc/systemd/system/scx.service.d/10-power-profile.conf" /etc/systemd/system/scx.service.d/10-power-profile.conf 644
    # Lid closed -> power-saver, opened -> previous profile (acpid + tuned-ppd).
    put_file "$HERE/files/etc/acpi/events/lid" /etc/acpi/events/lid 644
    put_file "$HERE/files/usr/local/bin/lid-powersave" /usr/local/bin/lid-powersave 755
    # Unplugged with the lid already closed -> suspend after 10 minutes.
    put_file "$HERE/files/usr/local/bin/lid-unplugged" /usr/local/bin/lid-unplugged 755
    put_file "$HERE/files/etc/systemd/system/lid-unplugged.service" /etc/systemd/system/lid-unplugged.service 644
    put_file "$HERE/files/etc/udev/rules.d/90-lid-unplugged.rules" /etc/udev/rules.d/90-lid-unplugged.rules 644
    sudo_run systemctl daemon-reload
    sudo_run udevadm control --reload
    install_user_files
}

# remove_scx_loader: this repo used to start the scheduler through scx_loader, in one fixed mode. Only one
# scheduler can run, so it has to stop before scx.service starts.
remove_scx_loader() {
    local conf=${SCX_LOADER_CONF:-/etc/scx_loader.toml}
    if [[ ! -e $conf ]]; then return 0; fi
    sudo_run systemctl disable --now scx_loader.service || warn "scx_loader did not stop: systemctl status scx_loader"
    sudo_run rm -f "$conf"
}

# install_opencode: the official build, because `opencode upgrade` and /update refuse the pacman one.
# The installer is not pinned: it runs without root, and OpenCode runs the latest one on every upgrade.
install_opencode() {
    say "OpenCode: official build in ~/.opencode/bin"
    local dir
    if [[ ! -x $HOME/.opencode/bin/opencode ]]; then
        dir=$(mktemp -d)
        if ! { run curl -fsSL https://opencode.ai/v2/install -o "$dir/install" && run bash "$dir/install" --no-modify-path; }; then
            rm -rf "$dir"
            warn "OpenCode was not installed: see the output above, then run this script again"
            return 0
        fi
        rm -rf "$dir"
    fi
    # A link in a directory already on PATH, so shells, services and the harness find it.
    run mkdir -p "$HOME/.local/bin"
    run ln -sfn ../../.opencode/bin/opencode "$HOME/.local/bin/opencode"
    if pacman -Q opencode &>/dev/null; then sudo_run pacman -R --noconfirm opencode; fi
}

# install_user_files: copy every file under files/home into $HOME (no root needed).
# An existing file that differs is kept once as <name>.pre-migration before it is replaced.
install_user_files() {
    local src dest mode
    while IFS= read -r src; do
        dest=$HOME/${src#"$HERE/files/home/"}
        if [[ -e $dest ]] && cmp -s "$src" "$dest"; then continue; fi
        if [[ -e $dest && ! -e $dest.pre-migration ]]; then run cp -a "$dest" "$dest.pre-migration"; fi
        mode=644
        if [[ -x $src ]]; then mode=755; fi
        run install -Dm"$mode" "$src" "$dest"
    done < <(find "$HERE/files/home" -type f | sort)
}

# setup_theme: libadwaita and GTK 4 apps follow the desktop colour scheme; GTK 3 reads its settings.ini.
setup_theme() {
    say "Dark colour scheme and JetBrains Mono Nerd Font (OLED black comes from the config files)"
    if [[ $(gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null) == "'prefer-dark'" ]]; then
        echo "already prefer-dark"
    else
        run gsettings set org.gnome.desktop.interface color-scheme prefer-dark || warn "gsettings failed (no session bus?)"
    fi
    run gsettings set org.gnome.desktop.interface font-name "JetBrainsMono Nerd Font Mono 10" || warn "gsettings font failed"
    run gsettings set org.gnome.desktop.interface cursor-size 12 || warn "gsettings cursor size failed"
    run gsettings set org.gnome.desktop.interface gtk-theme adw-gtk3-dark || warn "gsettings GTK theme failed"
    run gsettings set org.gnome.desktop.interface monospace-font-name "JetBrainsMono Nerd Font Mono 10" || warn "gsettings monospace font failed"
}

setup_shell() {
    say "Login shell: fish"
    local fish=/usr/bin/fish current
    if ! grep -qx "$fish" /etc/shells; then
        echo "$fish" | sudo_run tee -a /etc/shells >/dev/null
    fi
    current=$(getent passwd "$USER" | cut -d: -f7)
    if [[ $current == "$fish" ]]; then
        echo "$USER already uses fish"
    else
        sudo_run usermod -s "$fish" "$USER"
    fi
}

# hypr_wofi < hyprland.lua: point the menu at wofi and bind a lone Super tap to toggle it.
# The menu used to name hyprlauncher, which this setup does not install.
hypr_wofi() {
    local src
    src=$(cat)
    src=$(sed 's/local menu        = "hyprlauncher"/local menu        = "wofi --show drun"/' <<<"$src")
    printf '%s\n' "$src"
    if ! grep -q 'Super_L' <<<"$src"; then
        echo 'hl.bind("Super_L", hl.dsp.exec_cmd("pkill wofi || wofi --show drun"), { release = true })'
    fi
}

# hypr_file_manager < hyprland.lua: Super+E opens Nautilus instead of the Dolphin from the base install.
hypr_file_manager() {
    sed 's/local fileManager = "dolphin"/local fileManager = "nautilus"/'
}

# hypr_keybinds BLOCK < hyprland.lua: replace the KEYBINDINGS section with BLOCK (COSMIC layout),
# keep the rest of the file, and drop a stray Super_L launcher line left outside the section.
hypr_keybinds() {
    local block=$1 src start end before after
    src=$(cat)
    start=$(grep -n '^---- KEYBINDINGS ----$' <<<"$src" | cut -d: -f1)
    end=$(grep -n '^---- WINDOWS AND WORKSPACES ----$' <<<"$src" | cut -d: -f1)
    if [[ -z $start || -z $end ]]; then printf '%s\n' "$src"; return 0; fi
    before=$(sed -n "1,$((start-2))p" <<<"$src" | sed '/^hl\.bind("Super_L"/d')
    after=$(sed -n "$((end-1)),\$p" <<<"$src" | sed '/^hl\.bind("Super_L"/d')
    printf '%s\n' "$before"
    cat "$block"
    echo
    printf '%s\n' "$after"
}

# hypr_waybar < hyprland.lua: start the waybar top bar with the session, after mako. Adds the line once.
hypr_waybar() {
    local src
    src=$(cat)
    if grep -q 'exec_cmd("waybar")' <<<"$src"; then printf '%s\n' "$src"; return 0; fi
    sed 's/^\(\s*\)hl\.exec_cmd("mako")$/&\n\1hl.exec_cmd("waybar")/' <<<"$src"
}

# hypr_compact < hyprland.lua: start the workspace compaction with the session, after waybar. Adds the line once.
hypr_compact() {
    local src
    src=$(cat)
    if grep -q 'hypr-compact-workspaces' <<<"$src"; then printf '%s\n' "$src"; return 0; fi
    sed 's/^\(\s*\)hl\.exec_cmd("waybar")$/&\n\1hl.exec_cmd("$HOME\/.local\/bin\/hypr-compact-workspaces")/' <<<"$src"
}

# hypr_power_border < hyprland.lua: start the tuned profile border with the session, after the compaction. Adds the line once.
hypr_power_border() {
    local src
    src=$(cat)
    if grep -q 'exec_cmd(".*hypr-power-border")' <<<"$src"; then printf '%s\n' "$src"; return 0; fi
    sed 's/^\(\s*\)hl\.exec_cmd("$HOME\/\.local\/bin\/hypr-compact-workspaces")$/&\n\1hl.exec_cmd("$HOME\/.local\/bin\/hypr-power-border")/' <<<"$src"
}

# hypr_scale < hyprland.lua: monitor scale 1.25 ("auto" picks 1.5 on a 1920x1200 15" panel, which looks zoomed).
hypr_scale() {
    sed 's/^\(\s*\)scale    = .*,$/\1scale    = 1.25,/'
}

# hypr_xwayland < hyprland.lua: X11 apps (GParted) draw at the panel's real resolution instead of being stretched
# to the monitor scale, which blurs them. Xft.dpi gives their text its size back: 96 x the scale in hypr_scale.
# Adds both once.
hypr_xwayland() {
    local src
    src=$(cat)
    if grep -q 'force_zero_scaling' <<<"$src"; then printf '%s\n' "$src"; return 0; fi
    sed 's/^\(\s*\)hl\.exec_cmd("mako")$/&\n\1hl.exec_cmd("echo Xft.dpi: 120 | xrdb -nocpp -merge")/' <<<"$src"
    printf '%s\n' '' 'hl.config({' '    xwayland = { force_zero_scaling = true },' '})'
}

# hypr_qt_theme < hyprland.lua: Qt apps take colours and the file dialog from the GTK3 theme
# (adw-gtk3-dark), so the gtk.css palette covers GTK4, GTK3 and Qt. Adds the line once, after the cursor size.
hypr_qt_theme() {
    local src
    src=$(cat)
    if grep -q 'QT_QPA_PLATFORMTHEME' <<<"$src"; then printf '%s\n' "$src"; return 0; fi
    sed 's/^\(\s*\)hl\.env("HYPRCURSOR_SIZE", .*)$/&\n\1hl.env("QT_QPA_PLATFORMTHEME", "gtk3")/' <<<"$src"
}

# hypr_touchpad_scroll < hyprland.lua: touchpad natural scroll on (inverted direction).
hypr_touchpad_scroll() {
    sed 's/^\(\s*\)natural_scroll = false,$/\1natural_scroll = true,/'
}

# hypr_cursor_size < hyprland.lua: cursor 12px (XCURSOR_SIZE and HYPRCURSOR_SIZE).
hypr_cursor_size() {
    sed -e 's/^\(\s*hl\.env("XCURSOR_SIZE", \)"[0-9]*")$/\1"12")/' \
        -e 's/^\(\s*hl\.env("HYPRCURSOR_SIZE", \)"[0-9]*")$/\1"12")/'
}

# hypr_cursor < hyprland.lua: hide the pointer after 2s of rest and while typing; moving the mouse shows it again.
# Appends a cursor block once; the file has none by default.
hypr_cursor() {
    local src
    src=$(cat)
    if grep -q 'inactive_timeout' <<<"$src"; then printf '%s\n' "$src"; return 0; fi
    printf '%s\n' "$src"
    printf '%s\n' '' 'hl.config({' '    cursor = {' '        inactive_timeout = 2,' '        hide_on_key_press = true,' '    },' '})'
}

# hypr_gaps < hyprland.lua: windows 4px apart; the outer gap is 12px on the sides so the windows line up
# with the bar, and 8px at the top so the gap to the bar matches the gap between windows.
hypr_gaps() {
    sed -e 's/^\(\s*\)gaps_in  = .*,$/\1gaps_in  = 4,/' \
        -e 's/^\(\s*\)gaps_out = .*,$/\1gaps_out = { top = 8, left = 12, right = 12, bottom = 12 },/'
}

# hypr_rounding < hyprland.lua: window corners 12px (Apple-style outer radius), set in the decoration block.
hypr_rounding() {
    sed 's/^\(\s*\)rounding       = 10,$/\1rounding       = 12,/'
}

# hypr_active_border < hyprland.lua: focused border white with the last fifth blue. Hyprland spaces the colours
# evenly, so the repeated white sets the share. hypr-power-border changes the last colour by tuned profile and
# takes this one as the normal border. Replaces only Hyprland's default and this repo's old half-blue border.
hypr_active_border() {
    local src white='"rgba(ffffffff)"' new
    new="active_border   = { colors = {$white, $white, $white, $white, $white, \"rgba(0088ffff)\"}, angle = 45 },"
    src=$(sed -E "s/^(\s*)active_border\s*= \{ colors = \{(\"rgba\(33ccffee\)\", \"rgba\(00ff99ee\)\"|\"rgba\(ffffffff\)\", \"rgba\(0088ffff\)\")\}, angle = 45 \},/\1$new/")
    if ! grep -qF "$new" <<<"$src"; then warn "hyprland.lua has its own focused border (active_border); left as it is"; fi
    printf '%s\n' "$src"
}

# hypr_oled < hyprland.lua: palette for the desktop. Unfocused border: #595959; desktop background: #000000.
# Rewrites the unfocused border whatever it held, so a new palette replaces the old one. Adds background_color once.
hypr_oled() {
    local src
    src=$(cat)
    src=$(sed 's/^\(\s*\)inactive_border .*/\1inactive_border = "rgba(595959ff)",/' <<<"$src")
    if ! grep -q 'background_color' <<<"$src"; then
        src=$(sed 's/^\(\s*\)disable_hyprland_logo\(.*\)$/&\n\1background_color = "rgba(000000ff)",/' <<<"$src")
    fi
    printf '%s\n' "$src"
}

setup_hypr() {
    say "Hyprland: plain black background, no autogenerated warning, ABNT2 keyboard, autostart for polkit and mako, wofi on Super, Nautilus on Super+E, COSMIC keybinds, OLED colours"
    local conf=$HOME/.config/hypr/hyprland.lua
    # Hyprland writes it at its first start, from this same example; a fresh machine has not got there yet.
    local example=${HYPR_EXAMPLE:-/usr/share/hypr/hyprland.lua}
    if [[ ! -e $conf ]] && ! { [[ -r $example ]] && run install -Dm644 "$example" "$conf"; }; then
        warn "no $conf and no $example; Hyprland config skipped"
        return 0
    fi
    if [[ $DRY_RUN == 1 ]]; then
        echo "+ edit $conf: drop the autogenerated line, force_default_wallpaper=0, disable_hyprland_logo=true, kb_layout=br, kb_variant=abnt2, append hyprland.start autostart, menu=wofi, Super_L toggles wofi"
        return 0
    fi
    sed -i \
        -e '/hl.config({ autogenerated = true })/d' \
        -e 's/force_default_wallpaper = -1,/force_default_wallpaper = 0,/' \
        -e 's/disable_hyprland_logo   = false,/disable_hyprland_logo   = true,/' \
        -e 's/kb_layout  = "us",/kb_layout  = "br",/' \
        -e 's/kb_variant = "",/kb_variant = "abnt2",/' \
        "$conf"
    if ! grep -q 'hyprpolkitagent' "$conf"; then
        cat >> "$conf" <<'EOF'

hl.on("hyprland.start", function ()
  hl.exec_cmd("systemctl --user start hyprpolkitagent")
  hl.exec_cmd("mako")
end)
EOF
    fi
    hypr_wofi < "$conf" | hypr_file_manager | hypr_keybinds "$HERE/files/hypr/keybinds.lua" | hypr_active_border | hypr_oled | hypr_waybar | hypr_compact | hypr_power_border | hypr_rounding | hypr_gaps | hypr_cursor | hypr_cursor_size | hypr_qt_theme | hypr_touchpad_scroll | hypr_scale | hypr_xwayland > "$conf.tmp" && mv "$conf.tmp" "$conf"
}

setup_keyboard() {
    say "Keyboard: ABNT2 (pt-BR) for the console and X11"
    local want_vc=br-abnt2 now
    now=$(localectl status 2>/dev/null || true)
    if grep -q "VC Keymap: $want_vc" <<<"$now" && grep -q "X11 Layout: br" <<<"$now" \
        && grep -q "X11 Model: pc105" <<<"$now"; then
        echo "keyboard already set to $want_vc"
        return 0
    fi
    # pc105 is the XKB model; abnt2 is a layout variant, not a model.
    sudo_run localectl set-keymap "$want_vc"
    sudo_run localectl set-x11-keymap br pc105 abnt2
}

# setup_remote_access: SSH into the laptop over Tailscale only (keys only) and keep it awake with the lid closed on the charger.
setup_remote_access() {
    say "Remote access: SSH with keys only, lid close suspends only on battery"
    put_file "$HERE/files/etc/ssh/sshd_config.d/10-remote-access.conf" /etc/ssh/sshd_config.d/10-remote-access.conf 644
    put_file "$HERE/files/etc/systemd/logind.conf.d/50-lid-ignore.conf" /etc/systemd/logind.conf.d/50-lid-ignore.conf 644
    sudo_run systemctl reload systemd-logind || warn "logind did not reload; the lid setting applies after a reboot"
    # SSH is reachable only through Tailscale: closed on the LAN zone, the tailnet interface is trusted.
    sudo_run systemctl enable --now tailscaled
    sudo_run systemctl enable --now firewalld
    sudo_run firewall-cmd --permanent --zone=public --remove-service=ssh
    sudo_run firewall-cmd --permanent --zone=trusted --add-interface=tailscale0
    sudo_run firewall-cmd --reload
    # Last, behind the firewall. An sshd that already runs has to read the keys-only config; enable --now would not make it.
    sudo_run systemctl enable sshd
    sudo_run systemctl reload-or-restart sshd
    # Without it, logging out of the desktop stops the user services, OpenCode's server included.
    run loginctl enable-linger
}

enable_units() {
    say "Services"
    local u
    # Enable all first; a unit that fails to start (no AMD GPU for lactd, no browsers for psd) only warns.
    sudo_run systemctl enable "${SYSTEM_UNITS[@]}"
    for u in "${SYSTEM_UNITS[@]}"; do sudo_run systemctl start "$u" || warn "$u did not start: systemctl status $u"; done
    run systemctl --user enable "${USER_UNITS[@]}"
    for u in "${USER_UNITS[@]}"; do run systemctl --user start "$u" || warn "$u did not start: systemctl --user status $u"; done
    sudo_run limine-snapper-sync || warn "first limine-snapper-sync failed; it runs again on the next snapshot"
}

summary() {
    say "Done. Next:"
    cat <<'EOF'
  1. Reboot. The Limine menu should show "Arch Linux" with a "Snapshots" submenu.
  2. Check: snapper -c root list; systemctl --failed; systemctl --user --failed
  3. Log out and back in so fish becomes the login shell.
  4. The old limine.conf, if there was one, is where it was as limine.conf.pre-migration.
  5. Telegram/AyuGram theme: send ~/.local/share/telegram-themes/oled-black.tdesktop-theme
     to Saved Messages, open it from the chat and press Apply.
EOF
}

main() {
    preflight
    choose_power_tools
    setup_repos
    install_packages
    setup_limine
    setup_snapper
    setup_btrfs
    install_glue
    setup_power_tools
    setup_ideactl
    setup_shell
    install_opencode
    setup_harness
    setup_local_llm
    setup_hypr
    setup_theme
    setup_keyboard
    setup_lyks   # after the keyboard: its package rebuilds the initramfs, which holds the layout
    enable_units
    setup_remote_access
    summary
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then main "$@"; fi

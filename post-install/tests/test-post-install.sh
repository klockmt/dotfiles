#!/usr/bin/env bash
# Checks post-install.sh: its pure helpers on fixtures, then two full dry runs.
# Needs no root and no network; the dry runs read the host but change nothing.
# shellcheck disable=SC2016  # patterns in single quotes match literal $ in the files they check
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

# shellcheck source=post-install.sh
source ./post-install.sh   # defines the functions; main runs only when executed
set +e

fail=0
check() {   # check NAME EXPECTED ACTUAL
    if [[ $2 == "$3" ]]; then echo "ok    $1"
    else printf 'FAIL  %s\n--- expected\n%s\n--- got\n%s\n' "$1" "$2" "$3"; fail=1; fi
}
check_grep() {   # check_grep NAME PATTERN TEXT [absent]
    if grep -qE -- "$2" <<<"$3"; then found=1; else found=0; fi
    if [[ ${4:-} == absent ]]; then found=$((1 - found)); fi
    if [[ $found == 1 ]]; then echo "ok    $1"; else echo "FAIL  $1"; fail=1; fi
}
exit_code_of() { "$@"; echo $?; }

check "cmdline drops loader tokens, adds extras" \
    "root=PARTUUID=x rootflags=subvol=@ rw nowatchdog amdgpu.ppfeaturemask=0xffffffff" \
    "$(build_cmdline <<<'BOOT_IMAGE=/vmlinuz-linux root=PARTUUID=x rootflags=subvol=@ rw initrd=\amd-ucode.img')"
check "cmdline adds no duplicate extras" \
    "root=/dev/x nowatchdog amdgpu.ppfeaturemask=0xffffffff" \
    "$(build_cmdline <<<'root=/dev/x nowatchdog')"

arch_conf=$'[options]\nHoldPkg = pacman glibc\n\n[core]\nInclude = /etc/pacman.d/mirrorlist\n\n[extra]\nInclude = /etc/pacman.d/mirrorlist\n\n#[multilib]\n#Include = /etc/pacman.d/mirrorlist'
res=$(add_cachyos_repo <<<"$arch_conf")
check "[cachyos] goes last when nothing follows [extra]" \
    "options core extra cachyos" "$(grep -oE '^\[[a-z]+\]' <<<"$res" | tr -d '[]' | xargs)"
res=$(add_cachyos_repo <<<$'[options]\n[core]\nInclude = a\n[extra]\nInclude = a\n\n[multilib]\nInclude = a')
check "[cachyos] goes right after [extra], before [multilib]" \
    "options core extra cachyos multilib" "$(grep -oE '^\[[a-z]+\]' <<<"$res" | tr -d '[]' | xargs)"

check "kv_set replaces a commented key" $'a=1\nESP_PATH="/boot"\nb=2' \
    "$(kv_set ESP_PATH '"/boot"' <<<$'a=1\n#ESP_PATH="/efi"\nb=2')"
check "kv_set leaves ### comments that mention the key" $'### MAX_SNAPSHOT_ENTRIES=auto\nMAX_SNAPSHOT_ENTRIES=8' \
    "$(kv_set MAX_SNAPSHOT_ENTRIES 8 <<<'### MAX_SNAPSHOT_ENTRIES=auto')"

limine_conf=$'timeout: 3\n\n/Arch Linux (linux)\n    protocol: linux\n    path: boot():/vmlinuz-linux\n    module_path: boot():/initramfs-linux.img\n\n/+Arch Linux\ncomment: machine-id=abc\n  //linux\n  protocol: linux\n  kernel_path: boot():/abc/linux/vmlinuz-linux#deadbeef\n  module_path: boot():/abc/linux/initramfs-linux#cafe\n\n/Windows\n    protocol: efi\n    path: boot():/EFI/Microsoft/Boot/bootmgfw.efi'
res=$(drop_flat_linux_entries <<<"$limine_conf")
check_grep "flat linux entry removed" '^/Arch Linux \(linux\)' "$res" absent
check_grep "managed /+ entry kept" '^/\+Arch Linux' "$res"
check_grep "efi entry kept" '^/Windows' "$res"
check "boot_refs strips boot():/ and #hash" \
    $'EFI/Microsoft/Boot/bootmgfw.efi\nabc/linux/initramfs-linux\nabc/linux/vmlinuz-linux' "$(boot_refs <<<"$res")"

# The ESP is mounted for root only (0700): files on it must be looked up with sudo, or the backup is skipped.
esp=$(mktemp -d); mkdir "$esp/bin" "$esp/boot"
cat > "$esp/bin/sudo" <<EOF
#!/bin/sh
chmod 700 "$esp/boot"; "\$@"; rc=\$?; chmod 000 "$esp/boot"; exit \$rc
EOF
chmod +x "$esp/bin/sudo"
echo old > "$esp/boot/limine.conf"; echo new > "$esp/new"; chmod 000 "$esp/boot"
PATH="$esp/bin:$PATH" DRY_RUN=0 put_file "$esp/new" "$esp/boot/limine.conf" 644
PATH="$esp/bin:$PATH" DRY_RUN=0 put_file "$esp/new" "$esp/boot/limine.conf" 644
chmod 700 "$esp/boot"
check "limine: a root-only ESP still gets its backup, once" "new old" "$(cat "$esp/boot/limine.conf" "$esp/boot/limine.conf.pre-migration" 2>&1 | xargs)"
check_grep "limine: no plain test of a file on the ESP" '\[\[ .*-e \$(conf|ESP)' "$(declare -f setup_limine)" absent
# archinstall puts limine.conf next to its loader, where Limine reads it before the one at the top of the ESP.
mkdir -p "$esp/boot/EFI/arch-limine" "$esp/boot/EFI/limine"
printf '/Arch Linux (linux)\n    protocol: linux\n    path: boot():/vmlinuz-linux\n' > "$esp/boot/EFI/arch-limine/limine.conf"
printf 'timeout: 3\n' > "$esp/boot/EFI/limine/limine.conf"
PATH="$esp/bin:$PATH" DRY_RUN=0 ESP=$esp/boot retire_loader_confs >/dev/null 2>&1
chmod 700 "$esp/boot"
check "limine: the config next to the old loader steps aside, one without linux entries stays" \
    "EFI/arch-limine/limine.conf.pre-migration EFI/limine/limine.conf" "$(cd "$esp/boot" && find EFI -type f | LC_ALL=C sort | xargs)"
rm -rf "$esp"

fstab=$'# comment btrfs\nUUID=a / btrfs rw,noatime,subvol=/@ 0 0\nUUID=a /home btrfs rw,compress=zstd:3,subvol=/@home 0 0\nUUID=b /boot vfat rw 0 2'
res=$(add_compress <<<"$fstab")
check_grep "compress added to btrfs root" '^UUID=a / btrfs rw,noatime,subvol=/@,compress=zstd:1 0 0$' "$res"
check_grep "existing compress kept" 'compress=zstd:3,subvol=/@home 0 0$' "$res"
check_grep "vfat untouched" '^UUID=b /boot vfat rw 0 2$' "$res"
check_grep "comment untouched" '^# comment btrfs$' "$res"

check "nested snapshots path" "/@/.snapshots" "$(snapshot_path /@ '')"
check "separate @snapshots mount wins" "/@snapshots" "$(snapshot_path /@ /@snapshots)"

# Launcher: wofi on Super (the old menu pointed at hyprlauncher, which is not installed).
hypr_fixture=$'local menu        = "hyprlauncher"\nhl.bind(mainMod .. " + Q", hl.dsp.exec_cmd(terminal))'
res=$(hypr_wofi <<<"$hypr_fixture")
check_grep "menu uses wofi" '^local menu        = "wofi --show drun"$' "$res"
check_grep "menu no longer names hyprlauncher" 'hyprlauncher' "$res" absent
check_grep "super alone toggles wofi on release" \
    '^hl\.bind\("Super_L", hl\.dsp\.exec_cmd\("pkill wofi \|\| wofi --show drun"\), \{ release = true \}\)$' "$res"
check "launcher edit is idempotent" "$res" "$(hypr_wofi <<<"$res")"
check_grep "fish: CachyOS fish config is in PACKAGES" '^cachyos-fish-config$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "fish: c clears the screen and shows fastfetch with a logo sized to the terminal" 'fastfetch -c \$cfg --logo-width' "$(cat files/home/.config/fish/config.fish)"
check_grep "fish: logo width comes from the terminal width (COLUMNS)" 'COLUMNS' "$(cat files/home/.config/fish/config.fish)" "$(cat files/home/.config/fish/config.fish)"
check_grep "fish: user config loads the CachyOS config" '^source /usr/share/cachyos-fish-config/cachyos-config\.fish$' "$(cat files/home/.config/fish/config.fish)"
check_grep "fastfetch: logo comes from the Pictures folder, not a hardcoded home path" '"source": "~/Pictures/fastfetch/\*\.png"' "$(cat files/home/.config/fastfetch/config.jsonc)"
check_grep "fastfetch: logo is drawn with the kitty graphics protocol" '"type": "kitty-direct"' "$(cat files/home/.config/fastfetch/config.jsonc)"
check_grep "fastfetch: no fixed-width frame text in the config (frames come from the terminal width)" '┌' "$(cat files/home/.config/fastfetch/config.jsonc)" absent
check_grep "fastfetch frames: hardware frame placeholders" '@HW_TOP@' "$(cat files/home/.config/fastfetch/config.jsonc)"
check_grep "fastfetch frames: software frame placeholders" '@SW_BOTTOM@' "$(cat files/home/.config/fastfetch/config.jsonc)"
check_grep "frames leave a 12-column margin on the right" 'COLUMNS - \$logo - 12' "$(cat files/home/.config/fish/config.fish)"
check_grep "logo is always 40 columns" 'set -l logo 40' "$(cat files/home/.config/fish/config.fish)"
check_grep "fish greeting builds the same frames (no raw placeholders on login)" '^function fish_greeting' "$(cat files/home/.config/fish/config.fish)"
check_grep "c: frames are built from the terminal width" '__ff_frame top' "$(cat files/home/.config/fish/config.fish)"
dr() { printf '%s\n' "$@" | bash -c 'source files/home/.local/bin/desktop-ram; desktop_ram_report'; }
check "desktop ram: Hyprland alone and the whole interface, in MiB" "200 MiB (interface: 300 MiB)" "$(dr 'Hyprland 204800' 'waybar 51200' 'bash 999999' 'mako 51200')"
check "desktop ram: Hyprland not running" "0 MiB (interface: 0 MiB)" "$(dr 'bash 500')"
ffc=$(tr '\n' ' ' < files/home/.config/fastfetch/config.jsonc)
check_grep "desktop ram: fastfetch has a branch right under the memory line" '"type": "memory"[^}]*\}, *\{ "type": "command", "key": "│ │ └", "text": "\$HOME/\.local/bin/desktop-ram"' "$ffc"
check "fastfetch: no hardcoded /home/ path in the config" "" "$(grep -c '/home/' files/home/.config/fastfetch/config.jsonc | grep -v '^0$' || true)"
check_grep "hanoip tooling: python-pillow is in PACKAGES" '^python-pillow$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "hanoip tooling: tailscale is in PACKAGES" '^tailscale$' "$(printf '%s\n' "${PACKAGES[@]}")"
sshd_conf=$(cat files/etc/ssh/sshd_config.d/10-remote-access.conf 2>/dev/null)
check_grep "ssh: password login is off (keys only)" '^PasswordAuthentication no$' "$sshd_conf"
check_grep "ssh: keyboard-interactive login is off too" '^KbdInteractiveAuthentication no$' "$sshd_conf"
check_grep "ssh: root cannot log in" '^PermitRootLogin no$' "$sshd_conf"
lid_conf=$(cat files/etc/systemd/logind.conf.d/50-lid-ignore.conf 2>/dev/null)
check_grep "lid: on battery, closing it suspends" '^HandleLidSwitch=suspend$' "$lid_conf"
for k in HandleLidSwitchExternalPower HandleLidSwitchDocked; do
    check_grep "lid: $k is ignored" "^$k=ignore\$" "$lid_conf"
done
# lid-unplugged: a closed laptop waits 10 minutes for the charger. The fake sleep moves to the next line of
# $lu/ticks ("<not on ac> <lid closed>", 5 s each) and stops the script after the last one.
lu=$(mktemp -d)
cat > "$lu/sleep" <<'EOF'
#!/bin/sh
echo x >> "$LU/passed"
[ "$(wc -l < "$LU/passed")" -le "$(wc -l < "$LU/ticks")" ] || kill "$PPID"
EOF
cat > "$lu/tick" <<'EOF'
#!/bin/sh
sed -n "$(wc -l < "$LU/passed")p" "$LU/ticks" | cut -d' ' -f"$1"
EOF
cat > "$lu/systemd-ac-power" <<'EOF'
#!/bin/sh
exit "$(tick 1)"
EOF
cat > "$lu/busctl" <<'EOF'
#!/bin/sh
echo "b $(tick 2)"
EOF
cat > "$lu/systemctl" <<'EOF'
#!/bin/sh
echo "$* at $(wc -l < "$LU/passed")"
EOF
chmod +x "$lu"/*
# unplugged "<not on ac> <lid closed>" TICKS ...: what the script did and at which tick; "released" when it ended.
unplugged() {
    local i
    : > "$lu/passed"
    : > "$lu/ticks"
    while (($#)); do
        for ((i = 0; i < $2; i++)); do echo "$1" >> "$lu/ticks"; done
        shift 2
    done
    { LU=$lu PATH="$lu:$PATH" timeout 20 sh files/usr/local/bin/lid-unplugged && echo "released at $(wc -l < "$lu/passed")"; } 2>/dev/null | xargs
}
check "lid: unplugged while closed stays on for 10 minutes" "" "$(unplugged '0 true' 1 '1 true' 120)"
check "lid: unplugged while closed suspends after 10 minutes" "suspend at 122" "$(unplugged '0 true' 1 '1 true' 121)"
check "lid: the charger back in time cancels it, and the next time counts from zero" "" \
    "$(unplugged '0 true' 1 '1 true' 100 '0 true' 1 '1 true' 100)"
check "lid: closed right after unplugging suspends without the wait" "suspend at 2" "$(unplugged '0 false' 1 '1 true' 1)"
check "lid: opened during the wait hands the lid back to logind" "released at 12" "$(unplugged '0 true' 1 '1 true' 10 '1 false' 5)"
check "lid: unplugged while open hands the lid back to logind" "released at 2" "$(unplugged '0 false' 1 '1 false' 5)"
check "lid: on the charger it keeps watching" "" "$(unplugged '0 true' 50 '0 false' 50)"
rm -rf "$lu"
lu_rule=files/etc/udev/rules.d/90-lid-unplugged.rules
check "lid: the udev rule is valid" 0 "$(udevadm verify "$lu_rule" >/dev/null 2>&1; echo $?)"
check_grep "lid: a charger change starts the service" 'ENV\{POWER_SUPPLY_TYPE\}=="Mains", RUN\+="/usr/bin/systemctl --no-block start lid-unplugged\.service"' "$(cat "$lu_rule" 2>/dev/null)"
lu_unit=$(cat files/etc/systemd/system/lid-unplugged.service 2>/dev/null)
# logind suspends within 1 s of the charger going away: only its lid lock, taken before that, stops it.
check_grep "lid: the service holds logind's lid switch while the script runs" '^ExecStart=/usr/bin/systemd-inhibit --what=handle-lid-switch .*/usr/local/bin/lid-unplugged$' "$lu_unit"
check_grep "lid: the service starts at boot, before any charger change" '^WantedBy=multi-user\.target$' "$lu_unit"
check_grep "lid: the service is enabled" '^lid-unplugged\.service$' "$(printf '%s\n' "${SYSTEM_UNITS[@]}")"
lu_glue=$(DRY_RUN=1 bash -c 'source ./post-install.sh; put_file() { echo "put $2 $3"; }; install_user_files() { :; }; install_glue' 2>&1)
for f in '/etc/udev/rules.d/90-lid-unplugged.rules 644' '/etc/systemd/system/lid-unplugged.service 644' '/usr/local/bin/lid-unplugged 755'; do
    check_grep "lid: install_glue installs ${f% *}" "^put $f\$" "$lu_glue"
done
check_grep "lid: udev and systemd read the new files" 'daemon-reload.*udevadm control --reload' "$(tr '\n' ' ' <<<"$lu_glue")"

# scheduler: scx_lavd follows the CPU energy preference that every tuned profile sets.
sx=$(cat files/etc/systemd/system/scx.service.d/10-power-profile.conf 2>/dev/null)
check_grep "scheduler: scx.service runs scx_lavd" '^Environment=SCX_SCHEDULER_OVERRIDE=scx_lavd$' "$sx"
check_grep "scheduler: it follows the power profile" '^Environment=SCX_FLAGS_OVERRIDE=--autopower$' "$sx"
# With the bus it asks tuned-ppd, and gives up for good at the "unknown" of Kernel-comp.
check_grep "scheduler: it cannot reach the power slider" '^Environment=DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent$' "$sx"
check_grep "scheduler: install_glue installs the drop-in" '^put /etc/systemd/system/scx\.service\.d/10-power-profile\.conf 644$' "$lu_glue"
check_grep "scheduler: scx.service is enabled" '^scx\.service$' "$(printf '%s\n' "${SYSTEM_UNITS[@]}")"
check_grep "scheduler: scx_loader is not enabled next to it" '^scx_loader' "$(printf '%s\n' "${SYSTEM_UNITS[@]}")" absent
sl=$(mktemp -d); touch "$sl/scx_loader.toml"
scx_steps() { DRY_RUN=1 SCX_LOADER_CONF="$sl/scx_loader.toml" bash -c 'source ./post-install.sh; remove_scx_loader' 2>&1; }
check "scheduler: the old loader is stopped and its config removed" \
    "+ sudo systemctl disable --now scx_loader.service"$'\n'"+ sudo rm -f $sl/scx_loader.toml" "$(scx_steps)"
rm "$sl/scx_loader.toml"
check "scheduler: nothing to remove on a new machine" "" "$(scx_steps)"
rm -r "$sl"

ra=$(DRY_RUN=1 bash -c 'source ./post-install.sh; setup_remote_access' 2>&1)
check_grep "remote access: sshd starts at boot" 'systemctl enable sshd' "$ra"
# enable --now leaves a running sshd alone, and it would go on accepting passwords until the next boot.
check_grep "remote access: a running sshd reads the keys-only config" 'systemctl reload-or-restart sshd' "$ra"
check "remote access: the firewall is up before sshd" "--reload sshd" \
    "$(grep -oE 'firewall-cmd --reload|reload-or-restart sshd' <<<"$ra" | cut -d' ' -f2 | xargs)"
check_grep "remote access: tailscaled is enabled and started" 'systemctl enable --now tailscaled' "$ra"
check_grep "remote access: firewall is on" 'systemctl enable --now firewalld' "$ra"
check_grep "remote access: ssh is closed to the local network" 'firewall-cmd --permanent --zone=public --remove-service=ssh' "$ra"
check_grep "remote access: only the tailnet interface is trusted" 'firewall-cmd --permanent --zone=trusted --add-interface=tailscale0' "$ra"
check_grep "remote access: nothing re-opens ssh to the LAN" '--add-service=ssh' "$ra" absent
check_grep "remote access: user services stay up after logout" '^\+ loginctl enable-linger$' "$ra"
check_grep "remote access: firewalld is in PACKAGES" '^firewalld$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "remote access: main runs it" '^    setup_remote_access$' "$(sed -n '/^main()/,/^}/p' post-install.sh)"
check_grep "playwright-cli: the shell drives the system Chromium" '^set -gx PLAYWRIGHT_MCP_EXECUTABLE_PATH /usr/bin/chromium$' "$(cat files/home/.config/fish/conf.d/playwright.fish 2>/dev/null)"
check_grep "wofi is in PACKAGES" '^wofi$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "fuzzel is not in PACKAGES (wofi replaces it)" '^fuzzel$' "$(printf '%s\n' "${PACKAGES[@]}")" absent
check_grep "zenity is in PACKAGES (sudo askpass window)" '^zenity$' "$(printf '%s\n' "${PACKAGES[@]}")"
# File manager: Nautilus replaces the Dolphin that the base install left on Super+E.
check_grep "nautilus is in PACKAGES" '^nautilus$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "dolphin is not in PACKAGES" '^dolphin$' "$(printf '%s\n' "${PACKAGES[@]}")" absent
check_grep "setup removes dolphin when present" 'pacman -Q dolphin.*pacman -Rns --noconfirm dolphin' "$(cat post-install.sh)"
fm=$(hypr_file_manager <<<'local fileManager = "dolphin"')
check "file manager is nautilus" 'local fileManager = "nautilus"' "$fm"
check "file manager edit is idempotent" "$fm" "$(hypr_file_manager <<<"$fm")"

# Keybinds: the KEYBINDINGS section is replaced by the COSMIC layout; the rest of the file is kept.
kb_fixture=$'local terminal = "kitty"\n---------------------\n---- KEYBINDINGS ----\n---------------------\nhl.bind("OLD_BIND", x)\n\n\n--------------------------------\n---- WINDOWS AND WORKSPACES ----\n--------------------------------\nkeep me\nhl.bind("Super_L", old, { release = true })'
kb=$(hypr_keybinds files/hypr/keybinds.lua <<<"$kb_fixture")
check_grep "keybinds: old binds replaced" 'OLD_BIND' "$kb" absent
check_grep "keybinds: windows section kept" '^keep me$' "$kb"
check_grep "keybinds: Super+T opens terminal" '\+ T", hl\.dsp\.exec_cmd\(terminal\)' "$kb"
check_grep "keybinds: Super+Q closes window (COSMIC)" '\+ Q", hl\.dsp\.window\.close' "$kb"
check_grep "keybinds: Super+M maximizes (COSMIC)" '\+ M", hl\.dsp\.window\.fullscreen\(\{ mode = "maximized" \}\)' "$kb"
check_grep "keybinds: Super+Esc locks with hyprlock" 'hyprlock' "$kb"
check_grep "keybinds: Super+Ctrl+left goes to previous workspace" 'CTRL \+ left", +hl\.dsp\.focus\(\{ workspace = "e-1" \}\)' "$kb"
check "keybinds: Super_L launcher kept exactly once" 1 "$(grep -c '"Super_L"' <<<"$kb")"
check_grep "keybinds: Alt+Tab goes to the last window, on any workspace" 'hl\.bind\("ALT \+ Tab", hl\.dsp\.focus\(\{ last = true \}\)\)' "$(cat files/hypr/keybinds.lua)"
check_grep "keybinds: Alt+Shift+Tab cycles back" 'ALT \+ SHIFT \+ Tab' "$(cat files/hypr/keybinds.lua)"
check_grep "keybinds: Super+Tab kept" 'mainMod \.\. " \+ Tab"' "$(cat files/hypr/keybinds.lua)"
check_grep "keybinds: Super+Y toggles tiling for the workspace (COSMIC)" 'hl\.bind\(mainMod \.\. " \+ Y", function\(\)' "$(cat files/hypr/keybinds.lua)"
check_grep "keybinds: tiling off floats new windows on that workspace" 'hl\.on\("window\.open"' "$(cat files/hypr/keybinds.lua)"
check_grep "keybinds: tiling off centers the active window at half the screen area" 'math\.sqrt\(0\.5\)' "$(cat files/hypr/keybinds.lua)"
check_grep "keybinds: Super+B opens the default web browser" '\+ B", hl\.dsp\.exec_cmd\(browser\)' "$(cat files/hypr/keybinds.lua)"
check_grep "keybinds: browser is the xdg default, launched by gtk-launch" '^local browser = "gtk-launch \\"\$\(xdg-settings get default-web-browser\)\\""$' "$(cat files/hypr/keybinds.lua)"
check_grep "browser: xdg-utils is in PACKAGES (xdg-settings)" '^xdg-utils$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "browser: gtk3 is in PACKAGES (gtk-launch)" '^gtk3$' "$(printf '%s\n' "${PACKAGES[@]}")"
check "keybinds: applying twice changes nothing" "$kb" "$(hypr_keybinds files/hypr/keybinds.lua <<<"$kb")"

# OLED theme: pure black everywhere, dark GTK. Files live in files/home/.config and are copied by install_user_files.
for f in gtk-3.0/gtk.css gtk-4.0/gtk.css gtk-3.0/settings.ini gtk-4.0/settings.ini kitty/kitty.conf mako/config wofi/style.css hypr/hyprlock.conf; do
    check "theme ships $f" 0 "$(exit_code_of test -f "files/home/.config/$f")"
done
check_grep "gtk4 windows are black" '@define-color window_bg_color #000000;' "$(cat files/home/.config/gtk-4.0/gtk.css)"
check_grep "gtk3 windows are black" '@define-color window_bg_color #000000;' "$(cat files/home/.config/gtk-3.0/gtk.css)"
check_grep "gtk prefers dark" '^gtk-application-prefer-dark-theme=1$' "$(cat files/home/.config/gtk-4.0/settings.ini)"
check_grep "kitty background is black" '^background #000000$' "$(cat files/home/.config/kitty/kitty.conf)"
check_grep "kitty font is JetBrainsMono Nerd Font Mono" '^font_family JetBrainsMono Nerd Font Mono$' "$(cat files/home/.config/kitty/kitty.conf)"
check_grep "mako background is black" '^background-color=#000000' "$(cat files/home/.config/mako/config)"
check_grep "hyprlock background is black" '^ *color = rgb\(000000\)' "$(cat files/home/.config/hypr/hyprlock.conf)"
oled_fixture=$'    misc = {\n        disable_hyprland_logo   = true, -- If true\n    },\n    general = {\n        col = {\n            active_border   = { colors = {"rgba(33ccffee)", "rgba(00ff99ee)"}, angle = 45 },\n            inactive_border = "rgba(595959aa)",\n        },\n    },'
oled=$(hypr_oled <<<"$oled_fixture")
blue_end='active_border   = { colors = {"rgba(ffffffff)", "rgba(ffffffff)", "rgba(ffffffff)", "rgba(ffffffff)", "rgba(ffffffff)", "rgba(0088ffff)"}, angle = 45 },'
focused() { hypr_active_border <<<"            $1" 2>&1; }
check "hypr: Hyprland's default focused border becomes white with the last fifth blue" "            $blue_end" \
    "$(focused 'active_border   = { colors = {"rgba(33ccffee)", "rgba(00ff99ee)"}, angle = 45 },')"
check "hypr: the old half-blue focused border becomes white with the last fifth blue" "            $blue_end" \
    "$(focused 'active_border   = { colors = {"rgba(ffffffff)", "rgba(0088ffff)"}, angle = 45 },')"
check "hypr: a second run keeps the focused border, without a note" "            $blue_end" "$(focused "$blue_end")"
own_border='            active_border   = "rgba(ff00ffff)",'
check "hypr: a customised focused border is left alone" "$own_border" "$(hypr_active_border <<<"$own_border" 2>/dev/null)"
check_grep "hypr: a customised focused border gets a note" '^WARN: .*focused border' "$(hypr_active_border <<<"$own_border" 2>&1 >/dev/null)"
check_grep "hypr: the palette edit does not touch the focused border" '33ccffee' "$oled"
check_grep "hypr: setup runs the focused border edit" '\| hypr_active_border \|' "$(declare -f setup_hypr)"
check_grep "hypr: unfocused border is the discrete grey" 'inactive_border = "rgba\(595959ff\)",' "$oled"
check "hypr: a second run keeps the palette" "$oled" "$(hypr_oled <<<"$oled")"
check_grep "palette: alert red reaches mako critical (urgency=critical is the mako criteria)" '^\[urgency=critical\]$' "$(cat files/home/.config/mako/config)"
check_grep "palette: alert red reaches mako urgent border" '^border-color=#ff0000$' "$(cat files/home/.config/mako/config)"
check_grep "palette: hyprlock fail colour is red" '^ *fail_color = rgb\(ff0000\)' "$(cat files/home/.config/hypr/hyprlock.conf)"
check_grep "palette: kitty text is white" '^foreground #ffffff$' "$(cat files/home/.config/kitty/kitty.conf)"
# Corner radius: Apple-style concentric corners, outer 12px and inner 8px (inner = outer minus the 4px padding).
check_grep "notifications: 2px border like the windows" '^border-size=2$' "$(cat files/home/.config/mako/config)"
check_grep "notifications: font is JetBrains Mono Nerd Font Mono 10" '^font=JetBrainsMono Nerd Font Mono 10$' "$(cat files/home/.config/mako/config)"
check_grep "notifications: 12px from the screen edge, like the windows" '^outer-margin=12$' "$(cat files/home/.config/mako/config)"
check_grep "notifications: 8px padding and gap between them" '^padding=8$' "$(cat files/home/.config/mako/config)"
check_grep "notifications: 8px gap between stacked notifications" '^margin=8$' "$(cat files/home/.config/mako/config)"
check_grep "radius: mako notifications use 12px" '^border-radius=12$' "$(cat files/home/.config/mako/config)"
# Spacing: windows slightly closer together (4px), and the outer gap matches the bar edges (12px sides).
gp=$(hypr_gaps <<<$'        gaps_in  = 5,\n        gaps_out = 20,')
check_grep "spacing: gaps between windows are 4px" '^        gaps_in  = 4,$' "$gp"
check_grep "spacing: outer gap is 12px on the sides, like the bar" 'gaps_out = \{ top = 8, left = 12, right = 12, bottom = 12 \},' "$gp"
check_grep "spacing: bar to windows is 8px, same as between windows (4 gap + 2 border each side)" 'gaps_out = \{ top = 8, left = 12, right = 12, bottom = 12 \},' "$gp"
check_grep "waybar pills use the same 2px border as the windows" 'border: 2px solid #595959;' "$(cat files/home/.config/waybar/style.css)"
check "spacing: an already-applied table is updated to the new value" "        gaps_out = { top = 8, left = 12, right = 12, bottom = 12 }," "$(hypr_gaps <<<'        gaps_out = { top = 4, left = 12, right = 12, bottom = 12 },')"
cur=$(printf 'hl.env("X", "1")\n' | hypr_cursor)
check_grep "cursor: hides after 2s of inactivity" 'inactive_timeout = 2' "$cur"
check_grep "cursor: hides while typing" 'hide_on_key_press = true' "$cur"
cs=$(hypr_cursor_size <<<$'hl.env("XCURSOR_SIZE", "24")\nhl.env("HYPRCURSOR_SIZE", "24")')
check_grep "cursor size: xcursor 12px" '^hl\.env\("XCURSOR_SIZE", "12"\)$' "$cs"
check_grep "cursor size: hyprcursor 12px" '^hl\.env\("HYPRCURSOR_SIZE", "12"\)$' "$cs"
check_grep "cursor size: GTK cursor is 12" 'cursor-size 12' "$(sed -n '/^setup_theme()/,/^}/p' post-install.sh)"
check "cursor size: applying twice changes nothing" "$cs" "$(hypr_cursor_size <<<"$cs")"
# Qt follows the GTK3 theme (colours and file dialog), so one palette covers GTK4, GTK3 and Qt.
qt=$(hypr_qt_theme <<<$'hl.env("XCURSOR_SIZE", "12")\nhl.env("HYPRCURSOR_SIZE", "12")')
check_grep "qt theme: Qt apps use the GTK3 platform theme" '^hl\.env\("QT_QPA_PLATFORMTHEME", "gtk3"\)$' "$qt"
check "qt theme: applying twice changes nothing" "$qt" "$(hypr_qt_theme <<<"$qt")"
check_grep "qt theme: hypr_qt_theme is part of setup_hypr" 'hypr_qt_theme' "$(sed -n '/^setup_hypr()/,/^}/p' post-install.sh)"
check_grep "gtk3 theme: adw-gtk-theme is in PACKAGES" '^adw-gtk-theme$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "gtk3 theme: settings.ini names adw-gtk3-dark" '^gtk-theme-name=adw-gtk3-dark$' "$(cat files/home/.config/gtk-3.0/settings.ini)"
ts=$(hypr_touchpad_scroll <<<'            natural_scroll = false,')
check_grep "touchpad: natural scroll on (inverted)" '^            natural_scroll = true,$' "$ts"
check "touchpad: applying twice changes nothing" "$ts" "$(hypr_touchpad_scroll <<<"$ts")"
sc=$(hypr_scale <<<'    scale    = "auto",')
check "scale: monitor scale is 1.25" '    scale    = 1.25,' "$sc"
check "scale: an already-applied value is updated" '    scale    = 1.25,' "$(hypr_scale <<<'    scale    = 1,')"
check "scale: applying twice changes nothing" "$sc" "$(hypr_scale <<<"$sc")"
xw=$(hypr_xwayland <<<$'hl.on("hyprland.start", function ()\n  hl.exec_cmd("mako")\nend)')
check_grep "xwayland: X11 apps are not stretched by the compositor" '^    xwayland = \{ force_zero_scaling = true \},$' "$xw"
check_grep "xwayland: the session start sets the X11 text size" '^  hl\.exec_cmd\("echo Xft\.dpi: 120 \| xrdb -nocpp -merge"\)$' "$xw"
check "xwayland: the X11 text size is 96 dpi times the monitor scale" \
    "$(hypr_scale <<<'    scale    = "auto",' | awk '{ printf "%d", 96 * $3 }')" "$(sed -n 's/.*Xft\.dpi: \([0-9]*\).*/\1/p' <<<"$xw")"
check "xwayland: applying twice changes nothing" "$xw" "$(hypr_xwayland <<<"$xw")"
# hypr_first HOME [DRY_RUN]: setup_hypr for a user who never started Hyprland, so has no hyprland.lua yet
hf=$(mktemp -d)
printf '    force_default_wallpaper = -1,\n    kb_layout  = "us",\n' > "$hf/example.lua"
hypr_first() { mkdir -p "$hf/$1"; HOME=$hf/$1 DRY_RUN=${2:-0} HYPR_EXAMPLE=${3:-$hf/example.lua} bash -c 'source ./post-install.sh; setup_hypr' 2>&1; }
hypr_first new >/dev/null
check_grep "hypr: before the first login, the config starts from Hyprland's example" 'kb_layout  = "br"' "$(cat "$hf/new/.config/hypr/hyprland.lua" 2>&1)"
first=$(cat "$hf/new/.config/hypr/hyprland.lua" 2>/dev/null); hypr_first new >/dev/null
check "hypr: a second run changes nothing" "$first" "$(cat "$hf/new/.config/hypr/hyprland.lua" 2>/dev/null)"
check_grep "hypr: a dry run before the first login says so" "^\\+ install -Dm644 $hf/example.lua " "$(hypr_first dry 1)"
check "hypr: ... and writes nothing" "" "$(ls -A "$hf/dry")"
check_grep "hypr: without the example it only warns" '^WARN: .*Hyprland config skipped' "$(hypr_first none 0 "$hf/missing.lua")"
rm -rf "$hf"

check_grep "xwayland: hypr_xwayland is part of setup_hypr" '\| hypr_xwayland ' "$(sed -n '/^setup_hypr()/,/^}/p' post-install.sh)"
check_grep "xwayland: xrdb is installed" ' xorg-xrdb ' " ${PACKAGES[*]} "
for p in gparted xorg-xhost ntfsprogs dosfstools mtools; do
    check_grep "gparted: $p is installed" " $p " " ${PACKAGES[*]} "
done
check "cursor: applying twice adds the block once" "$cur" "$(printf '%s\n' "$cur" | hypr_cursor)"
check "spacing: gap edit is idempotent" "$gp" "$(hypr_gaps <<<"$gp")"
check_grep "radius: wofi window uses 12px" 'border-radius: 12px;' "$(tr '\n' ' ' < files/home/.config/wofi/style.css)"
check_grep "radius: wofi input uses 8px (concentric)" '#input \{[^}]*border-radius: 8px;' "$(tr '\n' ' ' < files/home/.config/wofi/style.css)"
rr=$(hypr_rounding <<<'        rounding       = 10,')
check_grep "radius: hyprland windows use 12px" '^        rounding       = 12,$' "$rr"
check "radius: hyprland rounding edit is idempotent" "$rr" "$(hypr_rounding <<<"$rr")"
check_grep "palette: gtk accent is blue" '@define-color accent_bg_color #0088ff;' "$(cat files/home/.config/gtk-4.0/gtk.css)"

# Waybar: top bar with workspaces + audio (left), clock (centre), CPU temp, RAM, network, battery (right).
wb=files/home/.config/waybar/config.jsonc
check "waybar ships config and style" "0 0" "$(exit_code_of test -f $wb) $(exit_code_of test -f files/home/.config/waybar/style.css)"
check_grep "waybar bar sits at the top" '"position": "top"' "$(cat $wb)"
check_grep "waybar left: workspaces" '"modules-left": \[[^]]*"hyprland/workspaces"' "$(cat $wb)"
check_grep "waybar left: audio module" '"modules-left": \[[^]]*"custom/audio"' "$(cat $wb)"
check_grep "waybar centre: clock" '"modules-center": \["clock"\]' "$(cat $wb)"
check_grep "waybar right: the power mode in its own pill, then the status pill" '"modules-right": \["custom/power-mode", "group/status"\]' "$(cat $wb)"
check_grep "waybar status pill: cpu temp, ram, network, battery" '"modules": \["temperature", "memory", "network", "battery"\]' "$(cat $wb)"
check_grep "waybar status and power mode are pills like the other groups" '#custom-power-mode, #status \{[^}]*border-radius: 12px;' "$(tr '\n' ' ' < files/home/.config/waybar/style.css)"
check_grep "waybar power mode is a circle: 20px and the 2px borders make the 24px of the bar" '#custom-power-mode \{ *padding: 0; *min-width: 20px;' "$(tr '\n' ' ' < files/home/.config/waybar/style.css)"
check "waybar power mode border is the grey of the other pills in every mode" 4 "$(grep -c 'linear-gradient(160deg, #595959 60%, #[0-9a-f]* 85%);$' files/home/.config/waybar/style.css)"
icon_size() { sed -n "/^#custom-power-mode$1 {/,/}/p" files/home/.config/waybar/style.css | sed -n 's/.*font-size: \([0-9]*\)px;$/\1/p'; }
check "waybar power mode icons look the same size: leaf and Tux 11px, scales 9px, bolt 12px" "11 9 12" "$(icon_size '') $(icon_size .balanced) $(icon_size .gaming)"
check_grep "waybar status icons keep the 6px gap inside the group" '#memory, #network, #battery \{ *margin-left: 6px;' "$(tr '\n' ' ' < files/home/.config/waybar/style.css)"
check_grep "waybar temperature reads the k10temp sensor by name" '"hwmon-by-name": "k10temp"' "$(cat $wb)"
check_grep "waybar clock shows weekday, day and time, no pipe" '"format": "\{:%a %d %H:%M\}"' "$(cat $wb)"
check_grep "waybar active workspace is white, not blue" '#workspaces button\.active \{[^}]*color: #ffffff;' "$(tr '\n' ' ' < files/home/.config/waybar/style.css)"
check_grep "waybar has no blue left on the workspace highlight" '#workspaces button\.active \{[^}]*#0088ff' "$(tr '\n' ' ' < files/home/.config/waybar/style.css)" absent
check_grep "waybar right side shows icons, not labels" '"format[a-z-]*": "(CPU|RAM|WiFi|LAN|BAT)' "$(cat $wb)" absent
check_grep "waybar clock is 13px, same as the rest of the bar" '^    font-size: 13px;$' "$(sed -n '/^#clock/,/}/p' files/home/.config/waybar/style.css)"
check_grep "kitty font size is 10 pt (matches the 13px bar)" '^font_size 10$' "$(cat files/home/.config/kitty/kitty.conf)"
check_grep "desktop fonts are 10 pt (matches the 13px bar)" 'JetBrainsMono Nerd Font Mono 10' "$(sed -n '/^setup_theme()/,/^}/p' post-install.sh)"
check_grep "waybar base text is 13px" '^    font-size: 13px;$' "$(sed -n '1,8p' files/home/.config/waybar/style.css)"
check_grep "waybar icons are 6px apart" '^  "spacing": 6,$' "$(cat files/home/.config/waybar/config.jsonc)"
check_grep "waybar bar is 24px tall, so the pills can be fully round" '^  "height": 24,$' "$(cat files/home/.config/waybar/config.jsonc)"
check_grep "waybar groups use the window radius, 12px (half of 24px = fully round)" '^    border-radius: 12px;$' "$(sed -n '/^\.modules-left,/,/^}/p' files/home/.config/waybar/style.css)"
check_grep "waybar clock padding is 6px each side" '^    padding: 0 6px;$' "$(sed -n '/^#clock {/,/}/p' files/home/.config/waybar/style.css)"
check_grep "waybar workspace dots are circles: same width and height" '^    min-width: 14px;$' "$(sed -n '/^#workspaces button {/,/}/p' files/home/.config/waybar/style.css)"
check_grep "waybar workspace dots are circles: same height" '^    min-height: 14px;$' "$(sed -n '/^#workspaces button {/,/}/p' files/home/.config/waybar/style.css)"
check_grep "waybar workspace dots have no side padding, so the glyph does not stretch them" '^    padding: 0;$' "$(sed -n '/^#workspaces button {/,/}/p' files/home/.config/waybar/style.css)"
check_grep "waybar pill edges are 4px from the first icon" '^    padding: 0 4px;$' "$(sed -n '/^\.modules-left,/,/^}/p' files/home/.config/waybar/style.css)"
check_grep "waybar clock padding is 6px each side (old 10px test replaced)" '^    padding: 0 6px;$' "$(sed -n '/^#clock {/,/}/p' files/home/.config/waybar/style.css)"
check_grep "waybar battery padding is 6px each side" '^    padding: 0 6px;$' "$(sed -n '/^#battery {/,/}/p' files/home/.config/waybar/style.css)"
check_grep "waybar groups are full pills (round ends, no straight sides)" '^    border-radius: 12px;$' "$(sed -n '/^\.modules-left,/,/^}/p' files/home/.config/waybar/style.css)"
check_grep "waybar workspace buttons are full pills" '^    border-radius: 999px;$' "$(sed -n '/^#workspaces button {/,/}/p' files/home/.config/waybar/style.css)"
check_grep "waybar uses the system font, in the variant that does not squeeze icons into one letter" '^ *font-family: "JetBrainsMono Nerd Font Propo", monospace;' "$(cat files/home/.config/waybar/style.css)"
check_grep "waybar centre clock is white" '#clock \{[^}]*color: #ffffff;' "$(tr '\n' ' ' < files/home/.config/waybar/style.css)"
bar_formats=$(grep -E '"format(-[a-z]+)?": ' $wb | grep -vE 'format-icons|"\{icon\}"|%H:%M')
check "waybar: every icon next to a value has its own size and rise" "$(wc -l <<<"$bar_formats")" \
    "$(grep -cE "\": \"<span size='[0-9.]+pt' rise='[0-9.]+pt'>[^<]+</span>" <<<"$bar_formats")"
check_grep "waybar audio module runs the audio script" '"exec": "\$HOME/.local/bin/waybar-audio"' "$(cat $wb)"
check "waybar audio script is executable" 0 "$(exit_code_of test -x files/home/.local/bin/waybar-audio)"
# Floating look: the bar is transparent and each group is a rounded pill.
check_grep "waybar bar floats with margins" '"margin-left": 12' "$(cat $wb)"
check_grep "waybar bar window is transparent" 'window#waybar \{ *background-color: transparent;' "$(tr '\n' ' ' < files/home/.config/waybar/style.css)"
check_grep "waybar groups are rounded pills" 'border-radius: 12px;' "$(cat files/home/.config/waybar/style.css)"

# Audio script: fake wpctl and pactl, so the icon for speaker, headphones and bluetooth is checked without hardware.
fake=$(mktemp -d)
cat > "$fake/wpctl" <<'EOF'
#!/usr/bin/env bash
case $1 in
    get-volume) echo "Volume: ${FAKE_VOL:-0.40}${FAKE_MUTE:-}" ;;
    inspect) echo "    node.name = \"${FAKE_NODE:-alsa_output.pci-0000_04_00.6.analog-stereo}\""
             echo '    node.description = "Ryzen HD Audio Controller Analog Stereo"' ;;
esac
EOF
cat > "$fake/pactl" <<'EOF'
#!/usr/bin/env bash
case $1 in
    get-default-sink) echo "alsa_output.default" ;;
    list) printf 'Sink #1\n\tName: alsa_output.default\n\tActive Port: %s\n' "${FAKE_PORT:-analog-output-speaker}" ;;
esac
EOF
chmod +x "$fake/wpctl" "$fake/pactl"
i_spk=$''; i_hp=$''; i_bt=$''; i_mute=$''
audio=$(PATH="$fake:$PATH" bash files/home/.local/bin/waybar-audio)
check_grep "laptop speaker shows the speaker icon and the percentage" "\"text\":\"<span size='[0-9.]+pt' rise='[0-9.]+pt'>$i_spk</span> 40%\"" "$audio"
check_grep "audio module names the device in the tooltip" 'Ryzen HD Audio Controller Analog Stereo' "$audio"
check_grep "audio module has no level bar" '█' "$audio" absent
check_grep "audio module is not muted by default" '"class":""' "$audio"
audio=$(FAKE_PORT=analog-output-headphones PATH="$fake:$PATH" bash files/home/.local/bin/waybar-audio)
check_grep "wired headphones show the headphones icon" "\"text\":\"<span size='[0-9.]+pt' rise='[0-9.]+pt'>$i_hp</span> 40%\"" "$audio"
audio=$(FAKE_NODE=bluez_output.AA_BB_CC_DD_EE_FF.1 PATH="$fake:$PATH" bash files/home/.local/bin/waybar-audio)
check_grep "bluetooth output shows the bluetooth icon" "\"text\":\"<span size='[0-9.]+pt' rise='[0-9.]+pt'>$i_bt</span> 40%\"" "$audio"
audio=$(FAKE_MUTE=' [MUTED]' PATH="$fake:$PATH" bash files/home/.local/bin/waybar-audio)
check_grep "audio module marks mute with the muted icon" "\"text\":\"<span size='[0-9.]+pt' rise='[0-9.]+pt'>$i_mute</span> 40%\".*\"class\":\"muted\"" "$audio"
printf '#!/bin/sh\nexit 1\n' > "$fake/wpctl"
check_grep "no sound output shows the muted icon in the same size" ">$i_mute</span>\".*\"class\":\"disconnected\"" "$(PATH="$fake:$PATH" bash files/home/.local/bin/waybar-audio)"
rm -rf "$fake"
check_grep "JetBrains Mono Nerd Font is in PACKAGES" '^ttf-jetbrains-mono-nerd$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "Symbols Nerd Font is no longer in PACKAGES" '^ttf-nerd-fonts-symbols$' "$(printf '%s\n' "${PACKAGES[@]}")" absent
check_grep "system fonts default to JetBrains Mono Nerd Font (monospace)" '<family>JetBrainsMono Nerd Font Mono</family>' "$(cat files/home/.config/fontconfig/fonts.conf)"
check_grep "system fonts: sans-serif also JetBrains Mono Nerd Font" '<family>JetBrainsMono Nerd Font Mono</family>' "$(sed -n '/sans-serif/,/<\/alias>/p' files/home/.config/fontconfig/fonts.conf)"
check_grep "desktop font setting is JetBrains Mono Nerd Font" 'font-name .*JetBrainsMono Nerd Font Mono' "$(sed -n '/^setup_theme()/,/^}/p' post-install.sh)"
# setup_theme with a fake gsettings that already reports prefer-dark: the font settings must still be written.
gs=$(mktemp -d); gslog="$gs/calls"
cat > "$gs/gsettings" <<EOF
#!/usr/bin/env bash
case \$1 in
    get) echo "'prefer-dark'" ;;
    set) echo "\$*" >> "$gslog" ;;
esac
EOF
chmod +x "$gs/gsettings"
PATH="$gs:$PATH" bash -c 'source ./post-install.sh; setup_theme' >/dev/null 2>&1
check_grep "theme: font set even when prefer-dark is already on" 'font-name JetBrainsMono Nerd Font Mono 10' "$(cat "$gslog" 2>/dev/null)"
check_grep "theme: monospace font set even when prefer-dark is already on" 'monospace-font-name JetBrainsMono Nerd Font Mono 10' "$(cat "$gslog" 2>/dev/null)"
check_grep "theme: GTK3 uses adw-gtk3-dark, so it reads the same palette as GTK4" 'gtk-theme adw-gtk3-dark' "$(cat "$gslog" 2>/dev/null)"
rm -rf "$gs"
check_grep "jq is in PACKAGES (audio module)" '^jq$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "socat is in PACKAGES (Hyprland event listeners)" '^socat$' "$(printf '%s\n' "${PACKAGES[@]}")"

# Workspace compaction: when a workspace empties, the ones after it move down, so 1-2-3-5 becomes 1-2-3-4.
ws() { printf '%s\n' "$@" | bash -c 'source files/home/.local/bin/hypr-compact-workspaces; workspace_moves'; }
check "compaction: a gap at 4 pulls 5 down to 4" "5 4" "$(ws 1 2 3 5)"
check "compaction: several gaps are closed in order" $'3 2\n4 3\n5 4' "$(ws 1 3 4 5)"
check "compaction: contiguous ids need no moves" "" "$(ws 1 2 3)"
check "compaction: no workspaces, no moves" "" "$(ws)"
wb_fixture=$'hl.on("hyprland.start", function ()\n  hl.exec_cmd("systemctl --user start hyprpolkitagent")\n  hl.exec_cmd("mako")\nend)'
wb_hypr=$(hypr_waybar <<<"$wb_fixture")
check_grep "hypr autostart starts waybar after mako" '^  hl\.exec_cmd\("waybar"\)$' "$wb_hypr"
check "hypr autostart adds waybar once" "$wb_hypr" "$(hypr_waybar <<<"$wb_hypr")"
check_grep "hypr autostart runs the workspace compaction" '^  hl\.exec_cmd\("\$HOME/\.local/bin/hypr-compact-workspaces"\)$' "$(hypr_compact <<<"$wb_hypr")"
check "hypr autostart adds compaction once" "$(hypr_compact <<<"$wb_hypr")" "$(hypr_compact <<<"$(hypr_compact <<<"$wb_hypr")")"

# Power border: hypr-power-border colours the focused border by tuned profile.
pb=files/home/.local/bin/hypr-power-border
border() { bash -c 'source "$1"; border_for "$2"' _ "$pb" "$1"; }
fifth() { echo "{ colors = { \"rgba(ffffffff)\", \"rgba(ffffffff)\", \"rgba(ffffffff)\", \"rgba(ffffffff)\", \"rgba(ffffffff)\", \"rgba($1)\" }, angle = 45 }"; }
check "power border: Ultra-Saver is white with the last fifth green" "$(fifth 55ff77ff)" "$(border Ultra-Saver)"
check "power border: powersave looks like Ultra-Saver" "$(fifth 55ff77ff)" "$(border powersave)"
check "power border: Gaming-mode is white with the last fifth red" "$(fifth ff3333ff)" "$(border Gaming-mode)"
check "power border: throughput-performance looks like Gaming-mode" "$(fifth ff3333ff)" "$(border throughput-performance)"
check "power border: Kernel-comp is white with the last fifth dark grey" "$(fifth 404040ff)" "$(border Kernel-comp)"
check "power border: Balanced, unknown and no profile keep the normal border" "nil nil nil nil" \
    "$(border Balanced) $(border balanced) $(border other) $(border '')"

# The whole listener against fakes. `after N` waits until N borders were set, so each fake speaks in turn.
pf=$(mktemp -d); mkdir -p "$pf/bin" "$pf/hypr/inst"; touch "$pf/evals"
cat > "$pf/bin/after" <<'EOF'
#!/usr/bin/env bash
for _ in {1..100}; do [[ $(wc -l < "$PF/evals") -ge $1 ]] && exit 0; sleep 0.05; done
EOF
cat > "$pf/bin/busctl" <<'EOF'
#!/usr/bin/env bash
[[ -s $PF/profile ]] || { echo "Call failed: Destination does not exist" >&2; exit 1; }
printf '{"type":"s","data":["%s"]}\n' "$(cat "$PF/profile")"
EOF
cat > "$pf/bin/hyprctl" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$PF/evals"; echo ok
EOF
cat > "$pf/bin/gdbus" <<'EOF'
#!/usr/bin/env bash
echo $$ > "$PF/gdbus.pid"
echo 'Monitoring signals on object /Tuned owned by com.redhat.tuned'
echo Ultra-Saver > "$PF/profile"; echo 'The name com.redhat.tuned is owned by :1.17'; after 1
echo Gaming-mode > "$PF/profile"; echo "/Tuned: com.redhat.tuned.control.profile_changed ('Gaming-mode', true, 'OK')"; after 2
echo Balanced > "$PF/profile"; echo "/Tuned: com.redhat.tuned.control.profile_changed ('Balanced', true, 'OK')"; after 3
rm "$PF/profile"; echo 'The name com.redhat.tuned does not have an owner'
exec sleep 60
EOF
cat > "$pf/bin/socat" <<'EOF'
#!/usr/bin/env bash
after 4; echo Kernel-comp > "$PF/profile"; echo 'openwindow>>1,1,kitty,kitty'; echo 'configreloaded>>'; after 5
EOF
cat > "$pf/bin/notify-send" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$PF/notices"; echo 7
EOF
chmod +x "$pf"/bin/*
power_border() { PF="$pf" PATH="$pf/bin:$PATH" XDG_RUNTIME_DIR="$pf" HYPRLAND_INSTANCE_SIGNATURE=inst timeout 20 bash "$pb"; }
power_border; rc=$?
check "power border: ends when Hyprland closes its socket" 0 "$rc"
check "power border: start, switch, tuned gone and config reload each set the border" \
    $'55ff77ff\nff3333ff\nnil\nnil\n404040ff' "$(grep -oE '55ff77ff|ff3333ff|nil|404040ff' "$pf/evals")"
check "power border: the normal border comes from the config, saved before the first change" 5 \
    "$(grep -cE '^eval power_border_normal = power_border_normal or hl\.get_config\("general\.col\.active_border"\); hl\.config\(.* or power_border_normal \} \} \}\)$' "$pf/evals")"
check "power border: only a switch notifies, and the next one takes its place" \
    $'0 Gaming-mode\n7 Balanced' "$(sed -n 's/.*--replace-id=\([0-9]*\).* \([^ ]*\)$/\1 \2/p' "$pf/notices" 2>/dev/null)"
for _ in {1..40}; do kill -0 "$(cat "$pf/gdbus.pid")" 2>/dev/null || break; sleep 0.05; done
check "power border: leaves no gdbus behind" gone "$(if kill -0 "$(cat "$pf/gdbus.pid")" 2>/dev/null; then echo running; else echo gone; fi)"
: > "$pf/evals"
flock "$pf/hypr/inst/power-border.lock" env PF="$pf" PATH="$pf/bin:$PATH" XDG_RUNTIME_DIR="$pf" HYPRLAND_INSTANCE_SIGNATURE=inst timeout 20 bash "$pb"
check "power border: a second listener on the same Hyprland quits" "0 " "$? $(cat "$pf/evals")"
rm -rf "$pf"

# Power mode pill: waybar-power-mode shows an icon by tuned profile, with the border colour of the focused window.
pm=files/home/.local/bin/waybar-power-mode
mode_json() { bash -c 'source "$1"; module_for "$2"' _ "$pm" "$1"; }
check "power mode: Ultra-Saver is a leaf" '{"text":"\uf06c","tooltip":"Ultra-Saver","class":"saver"}' "$(mode_json Ultra-Saver)"
check "power mode: Balanced is a pair of scales" '{"text":"\uf24e","tooltip":"Balanced","class":"balanced"}' "$(mode_json Balanced)"
check "power mode: Gaming-mode is a bolt" '{"text":"\uf0e7","tooltip":"Gaming-mode","class":"gaming"}' "$(mode_json Gaming-mode)"
check "power mode: Kernel-comp is Tux" '{"text":"\uebc6","tooltip":"Kernel-comp","class":"kernel"}' "$(mode_json Kernel-comp)"
check "power mode: the stock profiles look like ours" "saver balanced gaming" \
    "$(for p in powersave balanced throughput-performance; do mode_json "$p" | jq -r .class; done | xargs)"
check "power mode: another profile or none hides the pill" '{"text":""} {"text":""}' "$(mode_json other) $(mode_json '')"
check_grep "waybar runs the power mode script" '"exec": "\$HOME/.local/bin/waybar-power-mode"' "$(cat $wb)"
check "power mode script is executable" 0 "$(exit_code_of test -x $pm)"
pill_colour() { sed -n "/^#custom-power-mode$1 {/,/}/p" files/home/.config/waybar/style.css | sed -n 's/.*, #\([0-9a-f]*\) 85%);$/\1/p'; }
border_colour() { border "$1" | sed -n 's/.*rgba(\([0-9a-f]\{6\}\)ff)" }, angle.*/\1/p'; }
for m in saver:Ultra-Saver gaming:Gaming-mode kernel:Kernel-comp; do
    check "power mode: ${m#*:} has the colour of the window border" "$(border_colour "${m#*:}")" "$(pill_colour ".${m%%:*}")"
done
check_grep "power mode: Balanced has the colour of the normal window border" "rgba\($(pill_colour '')ff\)" "$(sed -n '/^hypr_active_border()/,/^}/p' post-install.sh)"

pf=$(mktemp -d); mkdir "$pf/bin"
cat > "$pf/bin/busctl" <<'EOF'
#!/usr/bin/env bash
[[ -s $PF/profile ]] || exit 1
printf '{"type":"s","data":["%s"]}\n' "$(cat "$PF/profile")"
EOF
cat > "$pf/bin/gdbus" <<'EOF'
#!/usr/bin/env bash
said() { for _ in {1..100}; do [[ $(wc -l < "$PF/out") -ge $1 ]] && return 0; sleep 0.05; done; }
echo $$ > "$PF/gdbus.pid"
echo 'Monitoring signals on object /Tuned owned by com.redhat.tuned'
echo Balanced > "$PF/profile"; echo 'The name com.redhat.tuned is owned by :1.17'; said 1
echo Gaming-mode > "$PF/profile"; echo "/Tuned: com.redhat.tuned.control.profile_changed ('Gaming-mode', true, 'OK')"; said 2
rm "$PF/profile"; echo 'The name com.redhat.tuned does not have an owner'
exec sleep 60
EOF
chmod +x "$pf"/bin/*; : > "$pf/out"
PF="$pf" PATH="$pf/bin:$PATH" bash "$pm" > "$pf/out" & pm_pid=$!
for _ in {1..100}; do [[ $(wc -l < "$pf/out") -ge 3 ]] && break; sleep 0.05; done
check "power mode: start, switch and tuned gone each update the pill" "balanced gaming null" "$(jq -r .class "$pf/out" | xargs)"
{ kill -KILL "$pm_pid"; wait "$pm_pid"; } 2>/dev/null
for _ in {1..40}; do kill -0 "$(cat "$pf/gdbus.pid")" 2>/dev/null || break; sleep 0.05; done
check "power mode: leaves no gdbus behind, even when killed" gone "$(if kill -0 "$(cat "$pf/gdbus.pid")" 2>/dev/null; then echo running; else echo gone; fi)"
rm -rf "$pf"

pb_hypr=$(hypr_compact <<<"$wb_hypr" | hypr_power_border)
check_grep "hypr autostart runs the power border" '^  hl\.exec_cmd\("\$HOME/\.local/bin/hypr-power-border"\)$' "$pb_hypr"
check "hypr autostart adds the power border once" "$pb_hypr" "$(hypr_power_border <<<"$pb_hypr")"
# A comment in keybinds.lua names the script; on a fresh hyprland.lua that alone must not count as started.
check_grep "hypr autostart runs the power border next to keybinds.lua" '^  hl\.exec_cmd\("\$HOME/\.local/bin/hypr-power-border"\)$' \
    "$( (cat files/hypr/keybinds.lua; hypr_compact <<<"$wb_hypr") | hypr_power_border)"

check_grep "hypr: desktop background is black" '^ +background_color = "rgba\(000000ff\)",$' "$oled"
check "hypr: oled edit is idempotent" "$oled" "$(hypr_oled <<<"$oled")"
# lid-powersave: a tuned profile without a power slider position (Kernel-comp) must come back too.
ld=$(mktemp -d)
mkdir "$ld/bin"
cat > "$ld/bin/busctl" <<'FAKE'
#!/bin/sh
echo "busctl $*" >> "$LID_CALLS"
echo 's "unknown"' # what tuned-ppd answers for a profile outside the slider
FAKE
cat > "$ld/bin/tuned-adm" <<'FAKE'
#!/bin/sh
echo "tuned-adm $*" >> "$LID_CALLS"
FAKE
chmod +x "$ld/bin/busctl" "$ld/bin/tuned-adm"
lid() {
    PATH="$ld/bin:$PATH" LID_CALLS="$ld/calls" LID_STATE="$ld/state" TUNED_ACTIVE="$ld/active" \
        sh files/usr/local/bin/lid-powersave "$1"
}
echo Kernel-comp > "$ld/active"
lid close
check_grep "lid: closing goes to power-saver" 'ActiveProfile s power-saver$' "$(cat "$ld/calls")"
echo Ultra-Saver > "$ld/active"
lid close
: > "$ld/calls"
lid open
check "lid: opening brings back the profile from before the first close" \
    "tuned-adm profile Kernel-comp" "$(cat "$ld/calls")"
: > "$ld/calls"
lid open
check "lid: a second open changes nothing" "" "$(cat "$ld/calls")"
# tuned-next's low battery check goes to the saver by itself and brings the profile back on the charger.
for saver in Ultra-Saver powersave; do
    echo "$saver" > "$ld/active"
    lid close
    echo Gaming-mode > "$ld/active"
    : > "$ld/calls"
    lid open
    check "lid: closed in $saver, opening keeps the profile the charger brought back" "" "$(cat "$ld/calls")"
done
# acpid keeps one event and one action per file: with two pairs, the last one wins and closing did nothing.
check "lid: the acpid rule holds one event" 1 "$(grep -c '^event=' files/etc/acpi/events/lid)"
lid_rule() { sed -n 's/^action=//p' files/etc/acpi/events/lid | tail -1 | sed "s|/usr/local/bin/|sh files/usr/local/bin/|; s|%e|$1|"; }
echo Balanced > "$ld/active"
for e in 'button/lid LID close' 'button/lid LID open'; do
    : > "$ld/calls"
    PATH="$ld/bin:$PATH" LID_CALLS="$ld/calls" LID_STATE="$ld/state" TUNED_ACTIVE="$ld/active" sh -c "$(lid_rule "$e")"
    check "lid: the acpid action runs on '$e'" 1 "$(wc -l < "$ld/calls")"
done
rm -rf "$ld"

i=5
for p in Ultra-Saver Balanced Gaming-mode Kernel-comp; do
    check_grep "hypr: Super+F$i switches to $p" "mainMod .. \" [+] F$i\", *hl.dsp.exec_cmd[(]\"tuned-adm profile $p\"[)]" "$(cat files/hypr/keybinds.lua)"
    i=$((i + 1))
done

th=$(mktemp -d)
HOME="$th" bash -c 'source ./post-install.sh; install_user_files' >/dev/null 2>&1
check "theme files copied into a fresh home" "0 0" "$(exit_code_of test -f "$th/.config/gtk-4.0/gtk.css") $(exit_code_of test -f "$th/.config/hypr/hyprlock.conf")"
rm -rf "$th"
check "askpass ships in the repo, executable" 0 \
    "$(exit_code_of test -x files/home/.local/bin/askpass-zenity)"
# install_user_files copies askpass into a fresh $HOME, and does nothing once it matches.
uh=$(mktemp -d)
res=$(HOME="$uh" bash -c 'source ./post-install.sh; install_user_files' 2>&1)
check "askpass copied into a fresh home" 0 "$(cmp -s files/home/.local/bin/askpass-zenity "$uh/.local/bin/askpass-zenity"; echo $?)"
check "askpass copy keeps the executable bit" 0 "$(exit_code_of test -x "$uh/.local/bin/askpass-zenity")"
res=$(HOME="$uh" bash -c 'source ./post-install.sh; install_user_files' 2>&1)
check "askpass step is silent when already in place" "" "$res"
rm -rf "$uh"

# The CachyOS installer runs as root: only the reviewed file may. curl hands over the tarball in $FAKE_TARBALL.
ci=$(mktemp -d); mkdir "$ci/bin" "$ci/cachyos-repo"
printf '#!/bin/sh\necho "installer ran"\n' > "$ci/cachyos-repo/cachyos-repo.sh"; chmod +x "$ci/cachyos-repo/cachyos-repo.sh"
tar -cJf "$ci/repo.tar.xz" -C "$ci" cachyos-repo
printf '#!/bin/sh\ncp "$FAKE_TARBALL" "$4"\n' > "$ci/bin/curl"
printf '#!/bin/sh\ncase $1 in ./cachyos-repo.sh) exec "$1" ;; esac\n' > "$ci/bin/sudo"
printf '#!/bin/sh\nexit 1\n' > "$ci/bin/grep"   # /etc/pacman.conf of a machine without the CachyOS repos
chmod +x "$ci"/bin/*
repos() {   # repos SUM: setup_repos on a fixed machine, with SUM as the pinned one
    PATH="$ci/bin:$PATH" FAKE_TARBALL="$ci/repo.tar.xz" TMPDIR="$ci" PORTABLE=0 DRY_RUN=0 \
        bash -c 'source ./post-install.sh; [[ -z $1 ]] || CACHYOS_INSTALLER_SHA256=$1; cleanup_cachyos_leftovers() { :; }; setup_repos' _ "$1" 2>&1
}
res=$(repos ""); rc=$?
check "cachyos: an installer that is not the reviewed one stops the script" 1 "$rc"
check_grep "cachyos: ... before it runs" 'installer ran' "$res" absent
check_grep "cachyos: ... and says why" '^ERROR: .* has sha256 [0-9a-f]{64}, expected [0-9a-f]{64}' "$res"
check_grep "cachyos: the reviewed installer runs" '^installer ran$' "$(repos "$(sha256sum "$ci/repo.tar.xz" | cut -d' ' -f1)")"
rm -rf "$ci"

# Leftovers of the manual CachyOS installer in $HOME: removed only once [cachyos] is configured.
lo=$(mktemp -d)
mkdir -p "$lo/home/cachyos-repo" && touch "$lo/home/cachyos-repo.tar.xz" "$lo/mirrorlist"
printf '[cachyos]\nInclude = x\n' > "$lo/pacman.conf"
(HOME="$lo/home" PACMAN_CONF="$lo/pacman.conf" CACHYOS_MIRRORLIST="$lo/mirrorlist" cleanup_cachyos_leftovers) >/dev/null
check "leftovers removed when cachyos is configured" "gone" \
    "$(if [[ -e $lo/home/cachyos-repo || -e $lo/home/cachyos-repo.tar.xz ]]; then echo kept; else echo gone; fi)"
mkdir -p "$lo/home/cachyos-repo" && touch "$lo/home/cachyos-repo.tar.xz"
printf '[core]\nInclude = x\n' > "$lo/pacman.conf"
(HOME="$lo/home" PACMAN_CONF="$lo/pacman.conf" CACHYOS_MIRRORLIST="$lo/mirrorlist" cleanup_cachyos_leftovers) >/dev/null
check "leftovers kept when cachyos is not configured" "kept" \
    "$(if [[ -e $lo/home/cachyos-repo && -e $lo/home/cachyos-repo.tar.xz ]]; then echo kept; else echo gone; fi)"
rm -rf "$lo"

# Full dry runs: must finish, call no sudo, and never install cachyos-hooks (it rebrands os-release).
for p in 1 0; do
    res=$(DRY_RUN=1 PORTABLE=$p bash ./post-install.sh 2>&1); rc=$?
    check "dry run PORTABLE=$p exits 0" 0 "$rc"
    check_grep "dry run PORTABLE=$p reaches the summary" '==> Done' "$res"
    check_grep "dry run PORTABLE=$p runs limine-update" '^\+ sudo limine-update$' "$res"
    check_grep "dry run PORTABLE=$p leaves the enroll commands to the hooks of limine-mkinitcpio-hook" 'COMMANDS_(BEFORE|AFTER)_SAVE' "$res" absent
    check_grep "dry run PORTABLE=$p never installs cachyos-hooks" 'cachyos-hooks' "$res" absent
    if [[ $p == 1 ]]; then
        check_grep "portable keeps Limine res of the NVRAM" 'SKIP_UEFI=yes ENABLE_LIMINE_FALLBACK=yes' "$res"
    else
        check_grep "fixed machine leaves NVRAM handling alone" 'SKIP_UEFI' "$res" absent
    fi
done

if bash -n post-install.sh; then echo "ok    bash -n"; else echo "FAIL  bash -n"; fail=1; fi
# Password over SSH: without a display the askpass waits on a private pipe that sudo-answer feeds.
rt=$(mktemp -d)
bin=$PWD/files/home/.local/bin
( env -u WAYLAND_DISPLAY -u DISPLAY XDG_RUNTIME_DIR="$rt" ASKPASS_TIMEOUT=20 "$bin/askpass-zenity" "test prompt" > "$rt/got" 2>/dev/null ) &
ap=$!
for _ in $(seq 50); do compgen -G "$rt/sudo-answer/*.fifo" > /dev/null && break; sleep 0.1; done
check "ssh askpass: pipe directory is private" 700 "$(stat -c %a "$rt/sudo-answer" 2>/dev/null)"
check "ssh askpass: pipe is private" 600 "$(stat -c %a "$rt"/sudo-answer/*.fifo 2>/dev/null)"
shown=$(printf 'dummy value\n' | XDG_RUNTIME_DIR="$rt" timeout 10 "$bin/sudo-answer" 2>&1)
wait "$ap"
check "ssh askpass: the typed line reaches sudo" "dummy value" "$(cat "$rt/got")"
check_grep "sudo-answer shows what is being authorized" '^command: .*test-post-install\.sh' "$shown"
check_grep "sudo-answer does not echo the password" 'dummy value' "$shown" absent
check "ssh askpass: nothing left behind" "" "$(ls -A "$rt/sudo-answer" 2>/dev/null)"
# A fake sudo asks for the password; its arguments are what the person reads before typing.
cat > "$rt/asking" <<'EOF'
#!/usr/bin/env bash
"$ASKPASS_BIN" "command: harmless" > /dev/null 2>&1; exit 0
EOF
chmod +x "$rt/asking"
answer_shows() {   # answer_shows ARGS...: what sudo-answer prints when `asking ARGS...` waits
    env -u WAYLAND_DISPLAY -u DISPLAY ASKPASS_BIN="$bin/askpass-zenity" XDG_RUNTIME_DIR="$rt" ASKPASS_TIMEOUT=20 "$rt/asking" "$@" &
    for _ in $(seq 50); do compgen -G "$rt/sudo-answer/*.fifo" > /dev/null && break; sleep 0.1; done
    printf 'dummy value\n' | XDG_RUNTIME_DIR="$rt" timeout 10 "$bin/sudo-answer" 2>&1
    wait $!
}
shown=$(answer_shows -A sh -c $'touch /root/x #\r\e[2Kcommand: pacman -Syu \u202e')
check "sudo-answer: control characters show as text, so no command hides behind another" \
    1 "$(grep -cF "asking -A sh -c \$'touch /root/x #\\r\\E[2Kcommand: pacman -Syu \\342\\200\\256'" <<<"$shown")"
check "sudo-answer: only plain text reaches the terminal" "" "$(LC_ALL=C tr -d '\n -~' <<<"$shown")"
check_grep "sudo-answer: the caller's prompt text is not shown" 'harmless' "$shown" absent
check_grep "sudo-answer: says how long the password counts" '^Without sudo -k, other sudo calls ' "$shown"
check_grep "sudo-answer: a long command is cut and says so" '\.\.\. \(cut: [0-9]{4} characters in all\)$' "$(answer_shows "$(printf 'x%.0s' {1..3000})")"
# With a display, the window names the command too. This zenity prints its arguments, one per line.
printf '#!/bin/sh\nprintf "%%s\\n" "$@" > "$WINDOW"\necho typed\n' > "$rt/zenity"; chmod +x "$rt/zenity"
printf '#!/usr/bin/env bash\n"$ASKPASS_BIN"; exit 0\n' > "$rt/asking"
window=$(DISPLAY=:fake PATH="$rt:$PATH" WINDOW="$rt/window" ASKPASS_BIN="$bin/askpass-zenity" "$rt/asking" -A touch /root/a_b $'c\rd')
check "askpass window: what is typed reaches sudo" typed "$window"
check "askpass window: the typed password is hidden" 1 "$(grep -cx -- '--hide-text' "$rt/window")"
check "askpass window: shows the command, escaped for zenity" 1 "$(grep -cF -- "asking -A touch /root/a__b \$'c\\\\rd'" "$rt/window")"
check_grep "askpass window: says how long the password counts" 'Without sudo -k, other sudo calls ' "$(cat "$rt/window")"
check "sudo-answer fails when nothing is waiting" 1 "$(XDG_RUNTIME_DIR="$rt" "$bin/sudo-answer" </dev/null >/dev/null 2>&1; echo $?)"
rm -rf "$rt"

# agent-root: the window length is chosen at start.
ar() { DRY_RUN=1 "$bin/agent-root" "$@" 2>&1; }
check_grep "agent-root: default window is 15 minutes" 'for 15 minutes' "$(ar start)"
check_grep "agent-root: window length is an argument" 'for 45 minutes' "$(ar start 45)"
for bad in 0 abc 481 -5 08; do
    check "agent-root: rejects $bad minutes" 2 "$(ar start "$bad" >/dev/null; echo $?)"
done
check_grep "tmux is in PACKAGES (agent-root)" '^tmux$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "keyring: gnome-keyring is in PACKAGES (unlocked at login by the login screen's PAM)" '^gnome-keyring$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "keyring: seahorse is in PACKAGES (view and edit saved secrets)" '^seahorse$' "$(printf '%s\n' "${PACKAGES[@]}")"
check_grep "keyring: the daemon socket is a user unit" '^gnome-keyring-daemon\.socket$' "$(printf '%s\n' "${USER_UNITS[@]}")"

# OpenCode's server: a user unit keeps it up, for the phone too.
oc_unit=$(cat files/home/.config/systemd/user/opencode.service 2>/dev/null)
check_grep "opencode: the server is a user unit" '^opencode\.service$' "$(printf '%s\n' "${USER_UNITS[@]}")"
check_grep "opencode: it comes back after any exit, a clean one too" '^Restart=always$' "$oc_unit"
check_grep "opencode: a restart leaves the open terminals alone" '^KillMode=process$' "$oc_unit"
check_grep "opencode: a build killed for lack of memory does not stop the server" '^OOMPolicy=continue$' "$oc_unit"
check_grep "opencode: it starts with the desktop, whose display the sudo window needs" '^WantedBy=graphical-session\.target$' "$oc_unit"
check_grep "opencode: playwright-cli finds Chromium" '^Environment=PLAYWRIGHT_MCP_EXECUTABLE_PATH=/usr/bin/chromium$' "$oc_unit"
check_grep "opencode: the unit runs the official build" '^ExecStart=%h/\.opencode/bin/opencode serve --service$' "$oc_unit"
check_grep "opencode: the pacman build, which cannot update itself, is not installed" '^opencode$' "$(printf '%s\n' "${PACKAGES[@]}")" absent
check "opencode: main installs it before the harness and the services that use it" "install_opencode setup_harness enable_units" \
    "$(sed -n '/^main()/,/^}/p' post-install.sh | grep -oE 'install_opencode|setup_harness|enable_units' | tr '\n' ' ' | sed 's/ $//')"
# A fake curl hands over an installer that writes the program where the real one does.
oc=$(mktemp -d); mkdir "$oc/bin" "$oc/home"
cat > "$oc/installer" <<'EOF'
echo "installer ran: $*"
mkdir -p "$HOME/.opencode/bin"; printf '#!/bin/sh\necho official\n' > "$HOME/.opencode/bin/opencode"; chmod +x "$HOME/.opencode/bin/opencode"
EOF
printf '#!/bin/sh\n[ -z "$FAKE_OFFLINE" ] || exit 6\ncp "%s" "$4"\n' "$oc/installer" > "$oc/bin/curl"
printf '#!/bin/sh\n[ -n "$FAKE_PACMAN_OPENCODE" ]\n' > "$oc/bin/pacman"
printf '#!/bin/sh\necho "sudo $*"\n' > "$oc/bin/sudo"
chmod +x "$oc"/bin/*
opencode_step() { HOME=$oc/home TMPDIR=$oc PATH="$oc/bin:$PATH" DRY_RUN=${1:-0} bash -c 'source ./post-install.sh; install_opencode' 2>&1; }
check_grep "opencode: a dry run only prints the official installer" '^\+ curl -fsSL https://opencode\.ai/v2/install -o ' "$(opencode_step 1)"
check "opencode: a dry run writes nothing" "" "$(ls -A "$oc/home")"
res=$(FAKE_OFFLINE=1 FAKE_PACMAN_OPENCODE=1 opencode_step); rc=$?
check "opencode: a failed download does not stop the script" 0 "$rc"
check_grep "opencode: ... it warns" '^WARN: OpenCode was not installed' "$res"
check_grep "opencode: ... and keeps the pacman build" '^sudo ' "$res" absent
check_grep "opencode: the installer leaves the shell files alone" '^installer ran: --no-modify-path$' "$(opencode_step)"
check "opencode: ~/.local/bin has it" official "$("$oc/home/.local/bin/opencode" 2>&1)"
res=$(FAKE_PACMAN_OPENCODE=1 opencode_step)
check_grep "opencode: a second run does not install again" 'installer ran' "$res" absent
check_grep "opencode: the pacman build goes away" '^sudo pacman -R --noconfirm opencode$' "$res"
rm -rf "$oc"

# Own projects (own-projects.sh): power tools and the AI setup come from their own repos.
pk=$(printf '%s\n' "${PACKAGES[@]}")
mainb=$(sed -n '/^main()/,/^}/p' post-install.sh)
for k in claude-code nodejs npm uv jq chromium ripgrep rustup docker docker-compose gitleaks tuned tuned-ppd; do
    check_grep "own projects: $k is in PACKAGES" "^$k\$" "$pk"
done
check_grep "docker.socket is enabled" '^docker\.socket$' "$(printf '%s\n' "${SYSTEM_UNITS[@]}")"
check_grep "the user is never put in the docker group (root by another name)" 'usermod.*docker|gpasswd.*docker' "$(cat post-install.sh own-projects.sh)" absent
check "own projects: main asks first, then installs power tools, ideactl and harness" "choose_power_tools setup_power_tools setup_ideactl setup_harness" \
    "$(grep -oE 'choose_power_tools|setup_power_tools|setup_ideactl|setup_harness' <<<"$mainb" | tr '\n' ' ' | sed 's/ $//')"
check "own projects: nothing AI is left in this repo" "" "$(cd ../ && ls -d harness setup tools 2>/dev/null)"

op=$(mktemp -d)
echo 'model name : AMD Ryzen 7 7735HS with Radeon Graphics' > "$op/7735hs"
echo 'model name : Intel(R) Core(TM) i5' > "$op/other"
for p in tuned-next ryzen-77735hs-klock; do mkdir -p "$op/cache/$p/.git"; done
mkdir "$op/cache/ryzen-77735hs-klock/scripts" "$op/home"
cat > "$op/cache/ryzen-77735hs-klock/scripts/install" <<'EOF'
#!/bin/sh
echo "fake ryzen-klock install DRY_RUN=$DRY_RUN"
EOF
chmod +x "$op/cache/ryzen-77735hs-klock/scripts/install"
# power CPU POWER_TOOLS CACHE: the dry run of both steps
power() { DRY_RUN=1 CPUINFO=$op/$1 POWER_TOOLS=$2 XDG_CACHE_HOME=$op/$3 bash -c 'source ./post-install.sh; choose_power_tools; echo "tools=$POWER_TOOLS"; setup_power_tools' 2>&1 </dev/null; }
installed() { grep -oE '^\+ sudo tuned-next-setup$|^fake ryzen-klock install DRY_RUN=1$' <<<"$1" | grep -oE 'tuned-next|ryzen-klock' | tr '\n' ' '; }
both=$(power 7735hs "" cache)
check "power tools: both by default on the 7735HS, tuned-next first" "tuned-next ryzen-klock " "$(installed "$both")"
check "power tools: only tuned-next when chosen" "tuned-next " "$(installed "$(power 7735hs tuned-next cache)")"
check "power tools: only ryzen-klock when chosen" "ryzen-klock " "$(installed "$(power 7735hs ryzen-klock cache)")"
check "power tools: other CPUs get tuned-next, without asking" "tuned-next " "$(installed "$(power other "" cache)")"
check "power tools: 'both' on another CPU leaves ryzen-klock out" "tuned-next " "$(installed "$(power other both cache)")"
check_grep "power tools: ryzen-klock alone on another CPU is an error" '^ERROR: ryzen-klock only runs on a Ryzen 7 7735HS$' "$(power other ryzen-klock cache)"
check_grep "power tools: an unknown value is an error that names it" "^ERROR: POWER_TOOLS is 'tuned', expected both, tuned-next or ryzen-klock\$" "$(power 7735hs tuned cache)"
check_grep "power tools: an existing clone is updated" '^\+ git -C .*/cache/tuned-next pull --ff-only$' "$both"
check_grep "power tools: tuned-next is built from its clone" '^\+ env -C .*/cache/tuned-next RUSTUP_TOOLCHAIN=stable makepkg -sif --noconfirm$' "$both"
check_grep "power tools: ryzen-klock gets ryzenadj from the AUR" '^\+ paru -S --needed ryzenadj-git ryzen_smu-dkms-git$' "$both"
check_grep "power tools: ryzen-klock has ryzen_smu loaded at boot" '^\+ write /etc/modules-load\.d/ryzen_smu\.conf:$' "$both"
check_grep "power tools: tuned-next alone does not load ryzen_smu" 'ryzen_smu\.conf' "$(power 7735hs tuned-next cache)" absent
fresh=$(power 7735hs "" empty)
for p in tuned-next ryzen-77735hs-klock; do
    check_grep "power tools: a fresh machine clones $p from beta" "^\+ git clone --branch beta https://github\.com/klockmt/$p\.git " "$fresh"
done
if command -v script >/dev/null; then
    asked=$(printf '2\n' | CPUINFO=$op/7735hs script -qec "bash -c 'source ./post-install.sh; choose_power_tools; echo tools=\$POWER_TOOLS'" /dev/null)
    check_grep "power tools: the answer to the question counts" 'tools=tuned-next' "$asked"
fi

check_grep "power tools: a dry run on a fresh machine shows the ryzen-klock install" '^\+ .*/ryzen-77735hs-klock/scripts/install$' "$fresh"
check_grep "power tools: a dry run on a fresh machine reports nothing missing" '^WARN' "$fresh" absent

# ideactl MODEL: the dry run on a laptop of that model
echo 'IdeaPad Slim 3 15ARP10' > "$op/slim3"
echo 'ThinkPad T14' > "$op/thinkpad"
ideactl() { DRY_RUN=1 LAPTOP_MODEL=$op/$1 XDG_CACHE_HOME=$op/empty bash -c 'source ./post-install.sh; setup_ideactl' 2>&1; }
check_grep "ideactl: built from its clone, with a toolchain rustup may not have yet" '^\+ env -C .*/ideactl/packaging RUSTUP_TOOLCHAIN=stable makepkg -sif --noconfirm$' "$(ideactl slim3)"
check "ideactl: other laptops do not get it" "" "$(ideactl thinkpad)"
check "ideactl: a machine that names no model does not stop the script" "" "$(ideactl missing; echo "${?/#0/}")"

lyks() { DRY_RUN=1 XDG_CACHE_HOME=$op/empty bash -c "source ./post-install.sh; put_file() { echo \"put \$2\"; }; ${1:-:}; setup_lyks" 2>&1; }
res=$(lyks)
check "lyks: linux-lts keeps the plain prompt before the package rebuilds the initramfs, then the login screen is switched" "put makepkg setup " \
    "$(grep -oE '^put /etc/mkinitcpio\.conf\.d/zz-lts-without-lyks\.conf$|/lyks/packaging/arch RUSTUP_TOOLCHAIN=stable makepkg|^\+ sudo lyks setup$' <<<"$res" | grep -oE '^put|makepkg|setup$' | tr '\n' ' ')"
check_grep "lyks: a package that did not build leaves the login screen alone" 'sudo lyks setup' "$(lyks 'build_package() { return 1; }')" absent
check "lyks: main installs it after the keyboard, whose layout goes into the initramfs" "setup_keyboard setup_lyks" \
    "$(grep -oE 'setup_keyboard|setup_lyks' <<<"$mainb" | tr '\n' ' ' | sed 's/ $//')"
lts_hooks() { bash -c 'KERNELVERSION=$1; HOOKS=(block lyks encrypt); source files/etc/mkinitcpio.conf.d/zz-lts-without-lyks.conf; echo "${HOOKS[*]}"' _ "$1"; }
check "lyks: linux-lts goes without its hook" "block encrypt" "$(lts_hooks 6.18.1-1-lts)"
check "lyks: other kernels keep it" "block lyks encrypt" "$(lts_hooks 7.4.0-6-cachyos)"

harness() { DRY_RUN=1 HOME=$op/home KLOCK_HARNESS_AGENTS=$1 bash -c 'source ./post-install.sh; setup_harness' 2>&1; }
check_grep "harness: installs a fixed version of the npm package, with its tools" '^\+ npx --yes klock-harness@[0-9]+\.[0-9]+\.[0-9]+ --yes --tools --tailscale$' "$(harness '')"
check_grep "harness: says how to use your own rules" 'set KLOCK_HARNESS_AGENTS and run again' "$(harness '')"
touch "$op/rules.md"
check_grep "harness: uses the rules file it is given" "^\+ npx .* --agents $op/rules\.md\$" "$(harness "$op/rules.md")"

# llm HOME SETUP...: the real run in a throwaway HOME; sudo, curl and systemctl are fakes that say what they got.
mkdir -p "$op/bin"
printf '#!/bin/sh\necho "sudo $*"\n' > "$op/bin/sudo"
printf '#!/bin/sh\necho "systemctl $*"\n' > "$op/bin/systemctl"
printf '#!/bin/sh\n[ -z "$FAKE_OFFLINE" ] || exit 6\necho "curl $*"; echo "${FAKE_MODEL:-model}" > "$5"\n' > "$op/bin/curl"
chmod +x "$op"/bin/*
llm() {
    HOME=$op/$1 PATH="$op/bin:$PATH" DRY_RUN=0 CPUINFO=$op/${2:-7735hs} bash -c \
        'source ./post-install.sh; LLM_SHA256=$(echo model | sha256sum | cut -d" " -f1); setup_local_llm' 2>&1
}
llm_home() { mkdir -p "$op/$1/.config/opencode"; echo '{"model":"mine","providers":{"other":{"name":"Other"}}}' > "$op/$1/.config/opencode/opencode.json"; }
llm_home llm; res=$(llm llm)
gguf=models/LFM2.5-8B-A1B-SOMPOA-heresy.i1-Q4_K_M.gguf
check "local model: downloaded into place" "model" "$(cat "$op/llm/$gguf")"
check "local model: OpenCode knows it, and keeps what was there" '"mine" "Other" "http://127.0.0.1:8090/v1"' \
    "$(jq '.model, .providers.other.name, .providers.local.settings.baseURL' "$op/llm/.config/opencode/opencode.json" | tr '\n' ' ' | sed 's/ $//')"
check_grep "local model: its socket is on" '^systemctl --user enable --now llm-local\.socket$' "$res"
check_grep "local model: a second run does not download again" '^curl ' "$(llm llm)" absent
for fault in FAKE_OFFLINE=1 FAKE_MODEL=changed; do
    llm_home "$fault"; res=$(export "${fault?}"; llm "$fault")
    check_grep "local model: $fault only warns" '^WARN: the local model was not downloaded' "$res"
    check "local model: $fault leaves no file" "" "$(ls "$op/$fault/models")"
    check_grep "local model: $fault leaves the socket off" 'llm-local\.socket' "$res" absent
done
gpu() { DRY_RUN=1 bash -c "source ./post-install.sh; root_check() { return $1; }; put_file() { echo \"put \$2\"; }; raise_gpu_memory" 2>&1; }
check "local model: a new GPU memory limit goes into the initramfs" "put /etc/modprobe.d/ttm.conf|+ sudo limine-mkinitcpio|" "$(gpu 1 | tr '\n' '|')"
check "local model: with the limit in place, the initramfs is left alone" "" "$(gpu 0)"
check "local model: other CPUs do not get it" "" "$(llm none other)"
check_grep "local model: the service loads the file that is downloaded" "/$gguf " "$(cat files/home/.config/systemd/user/llm-local.service)"
check_grep "local model: the port OpenCode uses is the one of the socket" '^ListenStream=127\.0\.0\.1:8090$' "$(cat files/home/.config/systemd/user/llm-local.socket)"
check "local model: main adds it after the harness, which writes OpenCode's settings" "setup_harness setup_local_llm" \
    "$(grep -oE 'setup_harness|setup_local_llm' <<<"$mainb" | tr '\n' ' ' | sed 's/ $//')"

mkdir -p "$op/home/Projects/config/AGENTS.md"; touch "$op/home/Projects/config/AGENTS.md/AGENTS.md"
check_grep "harness: finds the clone of the private rules" "^\+ npx .* --agents $op/home/Projects/config/AGENTS\.md/AGENTS\.md\$" "$(harness '')"
rm -rf "$op"

# The old udev-only ryzenadj setup kept the firmware's 23 W after boot until the charger moved.
for f in 99-ryzenadj.rules ryzen-ac.sh ryzen-bat.sh ryzen-apply ryzen-apply.service; do
    check "ryzen-klock: legacy $f is no longer shipped" "" "$(find files -name "$f")"
    check_grep "ryzen-klock: legacy $f is removed" "/$f( |;|\$)" "$(declare -f remove_legacy_ryzenadj)"
done
check_grep "ryzen-klock: the legacy unit is disabled" 'systemctl disable ryzen-apply\.service' "$(declare -f remove_legacy_ryzenadj)"
check_grep "ryzen-klock: no legacy unit is enabled" '^ryzen-apply' "$(printf '%s\n' "${SYSTEM_UNITS[@]}")" absent

if command -v shellcheck >/dev/null; then
    if shellcheck -x post-install.sh own-projects.sh local-llm.sh tests/test-post-install.sh; then echo "ok    shellcheck"
    else echo "FAIL  shellcheck"; fail=1; fi
fi

# Telegram/AyuGram theme: telegram-theme.py maps Telegram's night palette onto the desktop palette.
tg=$(mktemp -d)
python3 -I - "$tg/base.tdesktop-theme" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("colors.tdesktop-theme", "windowBg: #17212b; // bg\nwindowBgActive: #5288c1; // blue\nattentionButtonFg: #e53935; // red\nwindowSubTextFg: #708499; // grey\nhistoryPeer2NameFg: #7ed56f; // green\nshadowFg: #04080e56; // alpha\nmsgInBg: #182533; // bubble\ndialogsBg: windowBg; // ref\n")
PY
python3 -I tools/telegram-theme.py "$tg/base.tdesktop-theme" "$tg/out.tdesktop-theme" 2>/dev/null
tgc=$(python3 -I -c 'import sys,zipfile; print(zipfile.ZipFile(sys.argv[1]).read("colors.tdesktop-theme").decode())' "$tg/out.tdesktop-theme" 2>/dev/null)
check_grep "telegram theme: main background is pure black" '^windowBg: #000000;' "$tgc"
check_grep "telegram theme: blues take the accent hue (#0088ff)" '^windowBgActive: #1491ff;' "$tgc"
check_grep "telegram theme: reds take the alert hue (#ff0000)" '^attentionButtonFg: #ff....;' "$tgc"
check_grep "telegram theme: reds keep no green or blue" '^attentionButtonFg: #ff(..)\1;' "$tgc"
check_grep "telegram theme: blue-grey text becomes plain grey" '^windowSubTextFg: #848484;' "$tgc"
check_grep "telegram theme: other hues are kept" '^historyPeer2NameFg: #7ed56f;' "$tgc"
check_grep "telegram theme: alpha is kept" '^shadowFg: #00000056;' "$tgc"
check_grep "telegram theme: incoming bubble stays visible on black" '^msgInBg: #1a1a1a;' "$tgc"
check_grep "telegram theme: references to other keys are kept" '^dialogsBg: windowBg;' "$tgc"
check "telegram theme: chat background is a tiled image" 1 "$(python3 -I -c 'import sys,zipfile; print(int("tiled.png" in zipfile.ZipFile(sys.argv[1]).namelist()))' "$tg/out.tdesktop-theme" 2>/dev/null)"
rm -rf "$tg"
shipped=files/home/.local/share/telegram-themes/oled-black.tdesktop-theme
check "telegram theme: shipped theme file exists" 0 "$(exit_code_of test -f "$shipped")"
check_grep "telegram theme: shipped theme has the black background" '^windowBg: #000000;' "$(python3 -I -c 'import sys,zipfile; print(zipfile.ZipFile(sys.argv[1]).read("colors.tdesktop-theme").decode())' "$shipped" 2>/dev/null)"
check_grep "telegram theme: shipped theme has no night blue-grey left" '#17212b' "$(python3 -I -c 'import sys,zipfile; print(zipfile.ZipFile(sys.argv[1]).read("colors.tdesktop-theme").decode())' "$shipped" 2>/dev/null)" absent

if [[ $fail == 0 ]]; then echo "all passed"; else echo "SOME FAILED"; fi
exit "$fail"

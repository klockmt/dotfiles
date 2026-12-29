# shellcheck shell=bash
# The projects that live in their own repos: tuned-next, ryzen-klock, ideactl, lyks and klock-harness.
# post-install.sh sources this file; run, sudo_run, say, warn and die come from there.

OWN_PROJECTS=https://github.com/klockmt
KLOCK_HARNESS_VERSION=0.2.0   # npm never replaces a published version, so this one cannot change; bump it on a release

is_7735hs() { grep -q 'Ryzen 7 7735HS' "${CPUINFO:-/proc/cpuinfo}"; }

# choose_power_tools: sets POWER_TOOLS to both, tuned-next or ryzen-klock. Asks, unless the variable is already
# set or nobody can answer. ryzen-klock only knows the Ryzen 7 7735HS, so other machines get tuned-next.
choose_power_tools() {
    case ${POWER_TOOLS:-} in
        ''|both|tuned-next|ryzen-klock) ;;
        *) die "POWER_TOOLS is '$POWER_TOOLS', expected both, tuned-next or ryzen-klock" ;;
    esac
    if ! is_7735hs; then
        if [[ ${POWER_TOOLS:-} == ryzen-klock ]]; then die "ryzen-klock only runs on a Ryzen 7 7735HS"; fi
        POWER_TOOLS=tuned-next
        return 0
    fi
    if [[ -n ${POWER_TOOLS:-} ]]; then return 0; fi
    POWER_TOOLS=both
    if [[ $DRY_RUN == 1 || ! -t 0 ]]; then return 0; fi
    local answer
    printf '\nPower mode tools:\n  1) both (default)\n  2) tuned-next: the four power profiles\n  3) ryzen-klock: the watt limits of this CPU\n'
    read -rp 'Which ones? [1] ' answer
    case $answer in 2) POWER_TOOLS=tuned-next ;; 3) POWER_TOOLS=ryzen-klock ;; esac
}

# setup_power_tools: tuned-next first, because ryzen-klock follows the profile that tuned has active.
setup_power_tools() {
    remove_legacy_ryzenadj
    if [[ $POWER_TOOLS != ryzen-klock ]]; then setup_tuned_next; fi
    if [[ $POWER_TOOLS != tuned-next ]]; then setup_ryzen_klock; fi
}

# fetch_project NAME: clone it, or update the clone, in the cache. The projects are released from beta.
fetch_project() {
    local dir=${XDG_CACHE_HOME:-$HOME/.cache}/$1
    if [[ -d $dir/.git ]]; then
        run git -C "$dir" pull --ff-only || warn "$1: pull failed; installing the copy already there"
    else
        run git clone --branch beta "$OWN_PROJECTS/$1.git" "$dir" || { warn "$1: clone failed; not installed"; return 1; }
    fi
}

# build_package NAME [DIR]: build and install the package whose PKGBUILD is in the clone, or in DIR of it.
build_package() {
    # -f: the package of an earlier run may still be in the clone. The toolchain is named because rustup has
    # no default one on a fresh machine and refuses to run cargo; with a name, it downloads it.
    if ! run env -C "${XDG_CACHE_HOME:-$HOME/.cache}/$1${2:+/$2}" RUSTUP_TOOLCHAIN=stable makepkg -sif --noconfirm; then
        warn "$1: the package did not install; see the output above"
        return 1
    fi
}

setup_tuned_next() {
    say "tuned-next: power profiles Ultra-Saver, Balanced, Gaming-mode and Kernel-comp"
    fetch_project tuned-next || return 0
    build_package tuned-next || return 0
    sudo_run tuned-next-setup || warn "tuned-next-setup failed: see the output above"
}

setup_ryzen_klock() {
    say "ryzen-klock: watt limits for each power profile"
    local dir=${XDG_CACHE_HOME:-$HOME/.cache}/ryzen-77735hs-klock
    run paru -S --needed ryzenadj-git ryzen_smu-dkms-git || { warn "ryzen-klock needs ryzenadj; not installed"; return 0; }
    # The package does not load its module. ideactl reads the CPU watts through it too.
    echo ryzen_smu | write_root /etc/modules-load.d/ryzen_smu.conf 644
    fetch_project ryzen-77735hs-klock || return 0
    # Under DRY_RUN on a fresh machine the clone above was only printed.
    if [[ $DRY_RUN == 1 && ! -d $dir ]]; then run "$dir/scripts/install"; return 0; fi
    if [[ ! -x $dir/scripts/install ]]; then warn "ryzen-klock: $dir/scripts/install missing; not installed"; return 0; fi
    DRY_RUN=$DRY_RUN "$dir/scripts/install" || warn "ryzen-klock install failed: see the output above"
}

# setup_ideactl: the laptop panel and its fan module, which only knows this model.
setup_ideactl() {
    grep -qsx 'IdeaPad Slim 3 15ARP10' "${LAPTOP_MODEL:-/sys/class/dmi/id/product_version}" || return 0
    say "ideactl: laptop panel and fan control"
    fetch_project ideactl || return 0
    build_package ideactl packaging || return 0
}

# setup_lyks: the disk passphrase screen (with the "encrypt" hook) and the login screen, in place of ly.
setup_lyks() {
    say "lyks: disk passphrase and login screens"
    # First, because installing the package rebuilds the initramfs of every kernel.
    put_file "$HERE/files/etc/mkinitcpio.conf.d/zz-lts-without-lyks.conf" /etc/mkinitcpio.conf.d/zz-lts-without-lyks.conf 644
    fetch_project lyks || return 0
    build_package lyks packaging/arch || return 0
    sudo_run lyks setup || warn "lyks is not the login screen: see the output above"
}

# remove_legacy_ryzenadj: the udev rule, scripts and unit this repo used to ship; left in place they
# would apply a second set of limits next to ryzen-klock.
remove_legacy_ryzenadj() {
    local f
    if [[ -e /etc/systemd/system/ryzen-apply.service ]]; then sudo_run systemctl disable ryzen-apply.service; fi
    for f in /etc/udev/rules.d/99-ryzenadj.rules /usr/local/bin/ryzen-ac.sh /usr/local/bin/ryzen-bat.sh \
             /usr/local/bin/ryzen-apply /etc/systemd/system/ryzen-apply.service; do
        if [[ -e $f ]]; then sudo_run rm -f "$f"; fi
    done
}

# setup_harness: the AI setup (rules, skills, plugins, tools) comes from the klock-harness npm package.
# Your own rules file: KLOCK_HARNESS_AGENTS, or the usual clone of the private rules repo.
setup_harness() {
    say "AI setup: klock-harness"
    local rules=${KLOCK_HARNESS_AGENTS:-$HOME/Projects/config/AGENTS.md/AGENTS.md}
    local options=(--yes --tools --tailscale)
    if [[ -f $rules ]]; then options+=(--agents "$rules")
    else echo "no rules file at $rules: the installer uses its example; set KLOCK_HARNESS_AGENTS and run again"; fi
    run npx --yes "klock-harness@$KLOCK_HARNESS_VERSION" "${options[@]}" || warn "klock-harness failed: see the output above"
}

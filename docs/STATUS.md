# Status

What works, since when, and the evidence. Update it in the same change that
verifies a feature.

| Feature | Since | Evidence |
|---------|-------|----------|
| Power tools and AI setup come from their own repos (`post-install/own-projects.sh`: tuned-next, ryzen-klock, klock-harness) | not verified on a fresh machine | `post-install/tests/test-post-install.sh` ("power tools: …", "harness: …"), dry runs only. On this machine the three projects were installed by hand on 2026-12-22, not by this script. |
| gitleaks 8.30.1 scans the repos for secrets | 2026-12-15 | `gitleaks git --log-opts=--all` and `gitleaks dir` on dotfiles and AGENTS.md: no leaks. Installed here from the official release (checksum checked) into `~/.local/bin`, since sudo got no password; `post-install/tests` checks it is in `PACKAGES`. The pacman install itself is not yet run. |
| playwright-cli on the system Chromium | 2026-12-11 | `playwright-cli open https://example.com` → "Example Domain", then `close`. |
| X11 apps unscaled, with text sized by `Xft.dpi` (`hypr_xwayland` in `post-install.sh`) | 2026-12-22 | `post-install/tests/test-post-install.sh` ("xwayland: ..."). On this machine: `hyprctl getoption` shows the option on; a GTK3 app on X11 with a clean environment reads 120 dpi; a nested Hyprland 0.57.2 sets it at session start. |
| GParted opens on Wayland and has its NTFS and FAT tools | 2026-12-22 | `post-install/tests/test-post-install.sh` ("gparted: ..."). On this machine: the window opens; the tools created NTFS, FAT16 and FAT32 on image files and simulated an NTFS resize. Editing a real partition from the window: not tested. |
| `post-install.sh` dry runs (`PORTABLE=0` and `1`) | 2026-12-06 | `post-install/tests/test-post-install.sh`. |
| Focused border white with a last fifth by tuned profile, and a notification for each switch (`hypr-power-border`, started by `hypr_power_border` in `post-install.sh`); the normal blue one is set by `hypr_active_border` | 2026-12-22 | `post-install/tests/test-post-install.sh` ("power border: …", "hypr: … focused border …"). On this machine: the four tuned-next profiles gave the right colour (`hyprctl getoption`) and one notification that the next one replaced; the owner saw them. Not checked: the start with a new session. |
| Power mode on `Super+F5` to `Super+F8` | 2026-12-22 | `post-install/tests/test-post-install.sh` ("hypr: Super+F…"). On this machine: pressed by the owner, no password asked. |
| Closing the lid switches to the power saver, opening brings the mode back | 2026-12-22 | `post-install/tests/test-post-install.sh` ("lid: …"). On this machine: `Kernel-comp`, lid closed: `Ultra-Saver`; lid open: `Kernel-comp`. |
| Lid closed on battery suspends, also when the charger is unplugged later | 2026-12-23 | `post-install/tests/test-post-install.sh` ("lid: …"). On this machine: suspended on closing on battery, and 1 s after unplugging with the lid closed (by logind); `Balanced` came back both times. Not checked: unplugging after the lid has been closed for minutes. |

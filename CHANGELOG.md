# Changelog

All notable changes to this repo are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-12-29

A fresh machine now comes out of `post-install.sh` like the laptop in use: login screen, laptop panel, local model and desktop included.

Tested:
- `check.sh` runs every test suite, all passing.
- The full install ran in a VM, from a clean Arch Linux with an encrypted disk that names itself as this laptop: it finished, and a second run changed no file in `/etc`. After a reboot, lyks asked for the disk passphrase and the login, Hyprland opened with this configuration, and `linux-lts` started from the plain passphrase prompt.
- On the laptop: the scheduler with the four power profiles, the power mode in the top bar, and the charger unplugged with the lid closed for a few seconds.

Known issues:
- Not tested: the whole 10 minutes unplugged with the lid closed, the low battery fix with a real lid and battery, and the scheduler after a suspend.
- A VM cannot show the fan control, the ryzen-klock watt limits or an answer from the local model. There, the ryzen-klock service fails for lack of the real hardware. The laptop runs all three, set up before this script did it.
- `paru` asks "Proceed to review?" for each AUR package. Answering no cancels that package; the script warns and goes on.
- The CachyOS installer is pinned by SHA-256. When CachyOS publishes a new one, post-install stops until someone reads it and updates the sum.

### Added

- OpenCode's server stays up by itself (`opencode.service`, a user unit): it starts
  with the desktop, comes back after a crash and goes on after a logout, so a phone
  reaches it with no OpenCode window open. For this, user services now keep running
  after a logout (`loginctl enable-linger`).
- `post-install.sh` installs [ideactl](https://github.com/klockmt/ideactl), with its fan
  module, on an IdeaPad Slim 3 15ARP10.
- `post-install.sh` installs [lyks](https://github.com/klockmt/lyks), the disk passphrase
  and login screens, in place of ly. `linux-lts` keeps the plain passphrase prompt.
- `post-install.sh` sets up a local model for OpenCode on a Ryzen 7 7735HS
  (LFM2.5 8B on llama.cpp, a 4.8 GB download). It uses no memory until the first
  request, and frees it after 10 idle minutes.
- The top bar shows the power mode in a circle of its own, on the right: a leaf for
  `Ultra-Saver`, scales for `Balanced`, a bolt for `Gaming-mode` and Tux for
  `Kernel-comp`. Its grey border ends in the colour of the mode, the one on
  the focused window.

### Changed

- `post-install.sh` installs klock-harness 0.2.0 instead of 0.1.0. It sets up OpenCode
  only: Claude Code is still installed, because OpenCode reaches Claude through it, but
  gets no rules, hooks, plugins or skills.
- With the lid closed, losing the charger suspends the laptop after 10 minutes instead
  of at once, so a loose plug or a short power cut no longer takes it off the network.
  Closing the lid on battery still suspends at once.
- OpenCode comes from its official installer, in `~/.opencode/bin`, instead of pacman,
  so `opencode upgrade` and `/update` work. `post-install.sh` removes the pacman
  package when it finds it. A full system update no longer updates OpenCode.
- The CPU scheduler (`scx_lavd`) follows the power profile: it saves power in
  `Ultra-Saver`, balances in `Balanced` and goes for speed in `Gaming-mode` and
  `Kernel-comp`. It used to go for speed all the time, on battery too. It runs from
  `scx.service` instead of `scx_loader`, so `scxctl` no longer controls it.

### Fixed

- `post-install.sh` sets up Hyprland on a machine where nobody has logged in yet. It
  used to skip all of it, with a warning, until it was run again after the first login.
- `post-install.sh` has the `ryzen_smu` module loaded at boot when it installs
  ryzen-klock. Before, only a file made by hand on this laptop did.
- The laptop no longer stays in `Ultra-Saver` when the lid is closed on a low battery
  and opened again on the charger: the profile from before comes back.
- The icons in the top bar have the same size. The wide ones, such as Wi-Fi and the
  battery, used to be drawn smaller than the others.

## [0.1.1] - 2026-12-28

Adds the MIT license. Nothing changes in the scripts or the configuration.

Tested: `check.sh` runs every test suite, all passing.

Known issues: the same as 0.1.0. The full install was still not run on a clean machine or in a VM.

### Added

- MIT license.

### Fixed

- The notes of 0.1.0 no longer say that the repo is private.

## [0.1.0] - 2026-12-28

First release. It sets up this Arch and Hyprland laptop from a fresh install: the post-install script, the Hyprland and power settings, the AI tools, and the fixes from a security audit.

Tested: `check.sh` runs every shell test suite, all passing (shellcheck 0.12 clean). `post-install.sh` runs end to end with `DRY_RUN=1` without errors. The sudo password window was run with the real zenity and the real sudo on this laptop: it shows the command, hides the password, and gives nothing when cancelled. gitleaks found no secrets in the commits of this release.

Known issues:
- The full install was not run on a clean machine or in a VM. The CachyOS, SSH and klock-harness changes are checked only by simulated tests.
- The ryzen-klock watt limits are not verified on this laptop.
- The Hyprland session, lid close and battery behaviour were not tested on hardware for this release.
- The CachyOS installer is pinned by SHA-256. When CachyOS publishes a new one, post-install stops until someone reads it and updates the sum.
- klock-harness is pinned to 0.1.0; bump the pin with each of its releases.
- Old commits carry the author e-mail of the account in their author field.

### Added

- A notification names the power mode each time it changes (`hypr-power-border`).
- `Super+F5` to `Super+F8` switch the power mode: `Ultra-Saver`, `Balanced`,
  `Gaming-mode` and `Kernel-comp` (profiles of tuned-next).
- The border of the focused window shows the tuned profile in its last fifth;
  the rest is white. Light green for `Ultra-Saver` and `powersave`, red for
  `Gaming-mode` and `throughput-performance`, dark grey for `Kernel-comp`.
  Other profiles keep the border of `hyprland.lua` (`hypr-power-border`,
  started with the session).
- `post-install.sh` installs GParted with what it needs to open on Wayland
  (`xorg-xhost`) and to edit NTFS and FAT partitions (`ntfsprogs`,
  `dosfstools`, `mtools`).
- `post-install.sh` installs the anydoc CLI, and `harness/AGENTS.md` makes it
  the first choice to read documents: it is faster than markitdown and keeps
  the headings of PDFs. markitdown stays for the PDFs anydoc refuses, Outlook
  msg and hidden spreadsheet sheets. Uploading a scan for OCR
  (`--ocr hosted`) needs the user's approval.
- OpenCode gets the `opencode-session-comms` plugin (`0.2.1`, pinned in
  `opencode.json` by `harness/install.sh`), so sessions can message each other
  while their TUI tabs are open.
- OpenCode gets the `token-eco` plugin from npm, pinned in `harness/install.sh`
  (`token-eco@0.1.1`). It leaves unused tools out of new sessions and notes
  failures that repeat in one turn. Its plugin builds the Rust program with cargo
  on first load; without Rust it stays idle. Source: github.com/klockmt/token-eco.
  The expected gain here is small, 1-2%, so it is on trial.
- OpenCode compacts at 600k tokens on every model with a window above about 700k
  (`harness/opencode/plugins/compact-cap`); smaller models keep their own limit.
  OpenCode's built-in 432k cap on Claude models is turned off for this, so long
  Claude sessions send more tokens per step than before.
- `harness/install.sh` links the global agent rules, the commit-style skill
  and the commit hook into `~/.claude`, with `DRY_RUN=1` and backups of
  anything it replaces.
- `harness/install.sh` also links OpenCode's global rules
  (`~/.config/opencode/AGENTS.md`) to the same `harness/AGENTS.md`.
- OpenCode gets the same setup as Claude Code: a plugin that enforces the
  commit rules with the same `commit-rules.sh`, the context7 and playwright
  MCP servers, and the skills of Claude's plugins.
- `post-install.sh` installs `nodejs`, `npm` and `chromium` for the MCP
  servers and the plugin test.
- `post-install.sh` runs the harness installer as a user step.
- `post-install.sh` installs the AI tools: docker (socket, no docker group),
  uv, rtk and ai-memory (AUR), graphify, playwright-cli, and the ai-memory,
  ponytail and context-mode plugins for Claude Code. ai-memory, rtk,
  ponytail and context-mode are wired into OpenCode too.
- `harness/install.sh` registers rtk's Claude Code hook when rtk is installed.
- `harness/AGENTS.md` gains a Simplicity section adapted from ponytail's ultra
  level, replacing the ponytail plugin. Docstrings only on API functions.
- `harness/AGENTS.md` dependency rules keep "always" with one exception each:
  pure code is not injected, and a library whose API already fits is not
  wrapped.
- `harness/AGENTS.md` gains a Code part (style, comments, dependencies,
  structure, formatting, logging) and more test rules, after Fabio Akita's
  recommended AGENTS.md.
- Browser automation goes through `playwright-cli` and its skill, installed by
  `post-install.sh` for both agents; `AGENTS.md` sends web search to Parallel
  Search and scraping to `playwright-cli`.
- OpenCode hides the five claude.ai account skills that need Claude-only
  tools (built-in-browser, chrome-browser, computer-use, docs,
  google-workspace). `harness/install.sh` now appends to the user's
  `permissions` and `skills` lists instead of replacing them.
- `harness/install.sh` moves OpenCode's server to this machine's Tailscale
  address when Tailscale is logged in, so a phone on the tailnet can use
  OpenCode at home and away (pair it with `/web`). The LAN and the internet
  cannot reach it.
- OpenCode gets the Parallel Search MCP server (web search and fetch, no
  login), the same search Claude Code has through claude.ai.
- `harness/install.sh` turns off Claude Code's auto memory once ai-memory is
  installed, so ai-memory is the only memory between sessions. OpenCode has
  no memory of its own.
- `post-install.sh` installs the markitdown CLI (document extras only, no
  audio upload).
- `post-install.sh` installs gitleaks to scan git history for secrets
  before a push.
- `harness/AGENTS.md` tells both agents to read PDF and Office files through
  `markitdown <file>` on demand, with no MCP server.
- `check.sh` runs every test suite in the repo.
- `harness/token-eco`: plan for a token-saving OpenCode plugin, a probe
  plugin that logs the tokens of tool definitions per request, and a
  read-only report of token use, tool failures and failure loops from
  OpenCode's sessions.
- `harness/` and `setup/` imported from the former `AGENTS.md` and `SETUP.md`
  repos, with their history.
- OpenCode shows the Claude plan usage (5-hour and weekly windows) of the
  Claude Agent provider: in the prompt footer (`Claude 5h 40% · 7d 29%`,
  yellow from 75%, red from 90%) and in a `/claude-usage` dialog with reset
  times and extra usage. OpenCode's own `/usage` is unchanged. The plugin
  reads the usage Claude Code reports with each reply, so it needs no token
  or network and updates only when a Claude Agent reply arrives. It is
  published as the npm package `opencode-cc-usage`
  (github.com/klockmt/opencode-cc-usage), and `harness/install.sh` pins
  its version in `~/.config/opencode/cli.json`. Since 0.2.0,
  `/claude-usage-footer` hides the footer or brings it back.

### Changed

- Closing the lid on battery suspends the laptop. It used to stay on, for remote
  access, until the battery was empty. On the charger it still stays on, and
  unplugging it with the lid closed suspends it.
- The AI setup (rules, skills, hooks, plugins and tools) moved to its own project,
  [klock-harness](https://github.com/klockmt/klock-harness); `post-install.sh`
  installs it. Its global rules file is now private: point `KLOCK_HARNESS_AGENTS`
  at yours, or the installer uses its example.
- `post-install.sh` installs [tuned-next](https://github.com/klockmt/tuned-next)
  too, and asks whether tuned-next, ryzen-klock or both set the power mode (both
  by default; `POWER_TOOLS` answers ahead). ryzen-klock and ryzenadj go only to
  machines with a Ryzen 7 7735HS.
- The normal border of the focused window is white with only the last fifth
  blue, instead of fading to blue all along. `post-install.sh` replaces
  Hyprland's default border and its own old one; a customised border is left
  alone, with a warning.
- Docs put OpenCode first: it is the agent used day to day, with Claude
  models through its `claude-agent` provider; Claude Code is the SDK backend
  and fallback. The README tables, the session and shell-call diagrams and
  the useful commands now describe OpenCode, and a new tool must work there.
- `harness/AGENTS.md` rewritten shorter (about 25% fewer words) with the
  same rules. The commit section no longer assumes a harness, and says
  never to add an agent's co-author line even when a tool asks.
- playwright-cli drives the system Chromium instead of Brave.
- `setup/README.md` describes the current machine; `setup/SETUP.md` is kept
  as the audit of the previous one.
- The repo holds only versioned files; the copy of the old home directory
  moved out, and `.gitignore` ignores by rule instead of an allowlist.
- The commit-rules pointer in `harness/AGENTS.md` names its path in this repo.
- `harness/AGENTS.md` states "run the check before every commit and push"
  once, under Tests, instead of twice.
- The `harness/AGENTS.md` typing rule bans loose maps in any language, not
  only Python's `Dict`.

### Removed

- `harness/`, `setup/` and `tools/token-eco`: the first and the last are part of
  klock-harness, and the audit of the AI tools has a private repo of its own.
- The ponytail plugin from both agents and from `post-install.sh`, with its
  `~/.config/ponytail/config.json`: its rules now live in `harness/AGENTS.md`.

- The playwright MCP server: `harness/install.sh` drops the old OpenCode entry,
  and the Claude Code plugin is disabled (playwright-cli replaces it).

- The Free Claude Code route: `fcc` function, `nvidia-auto-proxy`,
  `fcc-sync-models.py` and their tests. `setup/freellmapi` stays.

### Fixed

- `DRY_RUN=1` on a new machine shows the ryzen-klock install instead of a false
  warning that it is missing.
- limine-snapper-sync no longer warns about deprecated settings on a new
  machine. One set up before keeps the two `COMMANDS_*_SAVE` lines in
  `/etc/limine-snapper-sync.conf`; delete them by hand.
- The Limine left by archinstall shows the new menu too. Its own `limine.conf`
  booted a kernel that upgrades no longer touch; it is kept as
  `limine.conf.pre-migration`.
- The backup of `limine.conf` is made when only root can read the ESP, as
  archinstall mounts it.
- On a fresh machine, `hypr-power-border` starts with the session. A comment in
  the keybinds made `post-install.sh` think it was already there.
- Closing the lid switches to the power saver. The acpid rule file held two
  rules, acpid keeps only the last one, and closing never did anything.
- Opening the lid brings back any tuned profile, also one without a power
  slider position such as `Kernel-comp`.
- `post-install.sh` installs `socat`. Without it, `hypr-compact-workspaces` did
  nothing on a fresh install.
- X11 apps (GParted) are sharp on the 1.25 monitor scale: Hyprland no longer
  stretches them, and `xorg-xrdb` sets `Xft.dpi` at session start so their
  text keeps its size. Icons and other pixel-sized parts are drawn smaller.
- The commit-style skill and the commit hook are installed and registered;
  before, the rules in `AGENTS.md` never reached Claude Code.
- The playwright MCP server starts and opens pages, in both agents: `npx`
  was missing, and it looked for Google Chrome instead of the installed
  Chromium.
- The ryzenadj power limits (33 W on the charger, battery profile off it)
  apply at boot and after resume too; before, the udev rule only fired on
  plug/unplug and the firmware's 23 W stayed until the charger moved.
  `post-install.sh` now builds and installs ryzen-klock from the
  ryzen-77735hs-klock repo (limits, game mode, adaptive iGPU clock) and
  removes the old `99-ryzenadj.rules`, `ryzen-ac.sh` and `ryzen-bat.sh`.

### Security

- `sudo-answer` shows control characters in the waiting command as plain text.
  Raw ones could erase the command and draw a harmless one in its place. It also
  says when a long command is cut, and leaves out the prompt text, which the
  caller chooses.
- The `sudo` password window shows the command it authorizes. It only said
  "sudo", so any program could ask for root without saying what for.
- The password window and `sudo-answer` say how long the password counts: without
  `sudo -k`, other `sudo` calls from the same terminal or script need none for
  some minutes. A comment claimed it authorized only the command shown.
- `post-install.sh` runs the CachyOS installer only if it is the reviewed file
  (pinned SHA-256). It ran as root whatever the mirror sent. When CachyOS updates
  it, the script stops and says so: read the new one, then update the sum.
- `post-install.sh` makes an `sshd` that already runs read the keys-only settings,
  and starts it only after the firewall. It used to accept passwords until the
  next boot.
- `post-install.sh` installs klock-harness 0.1.0 instead of whatever version npm
  has as the latest.

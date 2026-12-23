# dotfiles

Post-install script and configuration for an Arch Linux + Hyprland machine,
plus the rules, skills and plugins that AI coding agents run with. OpenCode
comes first: it is the agent used day to day, and it reaches Claude models
through its `claude-agent` provider (the Claude Agent SDK). Claude Code stays
installed as that SDK's backend and keeps the same setup as a fallback, so
everything here must work in OpenCode first.

## Layout

| Folder | What it is |
|--------|------------|
| [post-install/](post-install/) | `post-install.sh`: packages, Limine + snapper, btrfs upkeep, tuning, Hyprland, theme, remote access. `files/` holds the files it installs; `tests/` checks it. |
| [harness/](harness/) | AI agent setup: [AGENTS.md](harness/AGENTS.md) (global rules for OpenCode and Claude Code), [opencode/](harness/opencode/) (plugin and config fragment), [skills/](harness/skills/), [hooks/](harness/hooks/) and [install.sh](harness/install.sh), which links them into `~/.config/opencode` and `~/.claude`. |
| [setup/](setup/) | The AI tools on this machine: what is installed, what each agent gets, how a Bash call flows through the hooks ([setup/README.md](setup/README.md)); the freeLLMapi compose file; the audit of the previous machine. |
| [docs/](docs/) | [STATUS.md](docs/STATUS.md) (what works) and [PITFALLS.md](docs/PITFALLS.md) (bugs found and the rule each one left). |

## New machine

On a fresh Arch install, as your normal user (sudo is asked per step):

```sh
git clone https://github.com/klockmt/dotfiles.git
cd dotfiles
DRY_RUN=1 post-install/post-install.sh   # see what would change
post-install/post-install.sh
```

`post-install.sh` also runs `harness/install.sh`. To set up only the AI
harness on another machine:

```sh
DRY_RUN=1 harness/install.sh
harness/install.sh
```

What it sets up:

| | OpenCode (primary) | Claude Code (SDK backend, fallback) |
|-|--------------------|-------------------------------------|
| Global rules | `~/.config/opencode/AGENTS.md` → `harness/AGENTS.md` | `~/.claude/CLAUDE.md` → `harness/AGENTS.md` |
| commit-style skill | read from `~/.claude/skills` | `~/.claude/skills/commit-style` → `harness/skills/commit-style` |
| Other skills | `~/.claude/skills`, `~/.claude/plugins/synced`, ai-memory's in `~/.agents/skills` | Claude's own and its plugins' |
| Commit rules | `harness/opencode/plugins/commit-rules`, which runs `harness/hooks/commit-rules.sh` | the same script as a `PreToolUse` hook in `~/.claude/settings.json` |
| Claude plan usage | npm package [`opencode-cc-usage`](https://github.com/klockmt/opencode-cc-usage), pinned in `cli.json`: footer and `/claude-usage` | its own `/usage` |
| Session messaging | npm package `opencode-session-comms`, pinned in `opencode.json` (server and TUI): `session_comms` tool, `Alt+M` picker | none |
| Tool pruning and loop notes | npm package `token-eco`, pinned in `harness/install.sh` and installed by OpenCode on its next start; its plugin builds the Rust program with cargo on first load ([repo](https://github.com/klockmt/token-eco)) | none, by choice |
| Command rewrite (rtk) | rtk's own plugin, from `rtk init --opencode` (run by post-install) | `rtk hook claude` in `settings.json`, only when rtk is installed |
| Memory (ai-memory) | plugin, MCP bridge and skills from `ai-memory setup` (post-install) | Claude Code plugin |
| context-mode | OpenCode build of the plugin (post-install) | Claude Code plugin |
| Simplicity rules (from ponytail's ultra level) | `harness/AGENTS.md`, no plugin | same file |
| MCP servers | context7 and Parallel Search from `harness/opencode/opencode.json`; ai-memory's bridge | context7 from Claude's plugins, claude.ai connectors |
| Browser (playwright-cli and its skill, no browser MCP) | system Chromium, headless, from the fish shell variables (`post-install`) | the same, from `harness/claude/settings.json` (`env`) |
| Documents | `anydoc <file>` on demand, `markitdown <file>` when it fails (`harness/AGENTS.md`) | same |

Phone access (OpenCode only): with Tailscale logged in, the script moves
OpenCode's background server to the Tailscale address. On the phone, turn
Tailscale on, type `/web` in OpenCode on the PC and scan the QR code; the
phone stays signed in afterwards. Undo with `opencode service unset hostname`
and `opencode service restart`.

`opencode.json` and `settings.json` are merged, never replaced: keys of your
own stay. Anything the script replaces is kept once as `<name>.pre-harness`.
The rules and skills are links, so an edit in the repo takes effect at once.
A hand-written `opencode.jsonc` stops the install; move it to
`opencode.json` first.

The tools themselves (ai-memory, rtk, graphify, anydoc, markitdown, gitleaks,
playwright-cli, the context-mode plugins) are installed by `post-install.sh`
(`PACKAGES`, `setup_ai_tools`); [setup/README.md](setup/README.md) lists them.

A new tool or plugin goes in only if it works in OpenCode; Claude Code gets it
too when it can. Claude Code only, by choice: claude.ai connectors (Google
Drive, Canva, Chrome and so on) and the security-guidance plugin. OpenCode
only, by choice: token-eco.

## Checks

```sh
./check.sh
```

Runs every test suite: post-install, the commit hook, the harness installer,
the OpenCode plugins (needs `node`) and token-eco (needs `cargo`). No root
needed, and no network after cargo fetched its two dependencies. Run it
before every commit.

## Personal data

Nothing personal is committed. Values such as paths, serials or tokens go in
`.env` (ignored by git); [.env.example](.env.example) lists the names.

## History

`harness/` and `setup/` came from the former `AGENTS.md` and `SETUP.md`
repos, imported with their full history (`git log -- harness/`).
Changes are listed in [CHANGELOG.md](CHANGELOG.md).

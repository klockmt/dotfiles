# dotfiles

Post-install script and configuration for an Arch Linux + Hyprland machine,
plus the rules, skills and hooks that AI coding agents (Claude Code first) run
with.

## Layout

| Folder | What it is |
|--------|------------|
| [post-install/](post-install/) | `post-install.sh`: packages, Limine + snapper, btrfs upkeep, tuning, Hyprland, theme, remote access. `files/` holds the files it installs; `tests/` checks it. |
| [harness/](harness/) | AI agent setup: [AGENTS.md](harness/AGENTS.md) (global rules for Claude Code and OpenCode), [skills/](harness/skills/), [hooks/](harness/hooks/) and [install.sh](harness/install.sh), which links them into `~/.claude` and `~/.config/opencode`. |
| [setup/](setup/) | Reference for the Claude Code setup (plugins, MCP servers, memory, FCC route) with its helper scripts and their tests. See [setup/README.md](setup/README.md). |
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

It links `~/.claude/CLAUDE.md` and `~/.config/opencode/AGENTS.md` (OpenCode's
global rules) to `harness/AGENTS.md`, links `~/.claude/skills/commit-style` to
`harness/skills/commit-style`, and registers
`harness/hooks/commit-rules.sh` as a `PreToolUse` hook in
`~/.claude/settings.json`. Anything it replaces is kept once as
`<name>.pre-harness`. Because these are links, an edit in the repo takes
effect at once.

## Checks

```sh
./check.sh
```

Runs every test suite: post-install, the commit hook, the harness installer
and the Python tests in `setup/`. No root and no network needed. Run it
before every commit.

## Personal data

Nothing personal is committed. Values such as paths, serials or tokens go in
`.env` (ignored by git); [.env.example](.env.example) lists the names.

## History

`harness/` and `setup/` came from the former `AGENTS.md` and `SETUP.md`
repos, imported with their full history (`git log -- harness/`).
Changes are listed in [CHANGELOG.md](CHANGELOG.md).

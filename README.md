# dotfiles

Post-install script and configuration for an Arch Linux + Hyprland machine,
plus the rules, skills and hooks that AI coding agents (Claude Code first) run
with.

## Layout

| Folder | What it is |
|--------|------------|
| [post-install/](post-install/) | `post-install.sh`: packages, Limine + snapper, btrfs upkeep, tuning, Hyprland, theme, remote access. `files/` holds the files it installs; `tests/` checks it. |
| [harness/](harness/) | AI agent setup: [AGENTS.md](harness/AGENTS.md) (global rules for Claude Code and OpenCode), [skills/](harness/skills/), [hooks/](harness/hooks/) and [install.sh](harness/install.sh), which links them into `~/.claude` and `~/.config/opencode`. |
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

| | Claude Code | OpenCode |
|-|-------------|----------|
| Global rules | `~/.claude/CLAUDE.md` → `harness/AGENTS.md` | `~/.config/opencode/AGENTS.md` → `harness/AGENTS.md` |
| commit-style skill | `~/.claude/skills/commit-style` → `harness/skills/commit-style` | read from `~/.claude/skills` |
| Other skills | Claude's own and its plugins' | `~/.claude/skills` and `~/.claude/plugins/synced` |
| Command rewrite (rtk) | `rtk hook claude` in `settings.json`, only when rtk is installed | rtk's own plugin, from `rtk init --opencode` (run by post-install) |
| context-mode | Claude Code plugin | OpenCode build of the same plugin (post-install) |
| Simplicity rules (from ponytail's ultra level) | `harness/AGENTS.md`, no plugin | same file |
| Commit rules hook | `harness/hooks/commit-rules.sh` as a `PreToolUse` hook in `~/.claude/settings.json` | `harness/opencode/plugins/commit-rules`, which runs the same script |
| MCP servers | context7 comes from Claude's plugins | context7 and Parallel Search from `harness/opencode/opencode.json` |
| Browser (playwright-cli and its skill, no browser MCP) | `harness/claude/settings.json` (`env`): system Chromium, headless | the same variable from the fish shell (`post-install`) |

Phone access (OpenCode only): with Tailscale logged in, the script moves
OpenCode's background server to the Tailscale address. On the phone, turn
Tailscale on, type `/web` in OpenCode on the PC and scan the QR code; the
phone stays signed in afterwards. Undo with `opencode service unset hostname`
and `opencode service restart`.

`settings.json` and `opencode.json` are merged, never replaced: keys of your
own stay. Anything the script replaces is kept once as `<name>.pre-harness`.
The rules and skills are links, so an edit in the repo takes effect at once.
A hand-written `opencode.jsonc` stops the install; move it to
`opencode.json` first.

The tools themselves (ai-memory, rtk, graphify, playwright-cli, the
context-mode plugin) are installed by `post-install.sh`
(`setup_ai_tools`); [setup/README.md](setup/README.md) lists them.

Claude Code only, by choice: claude.ai connectors (Google Drive, Canva,
Chrome and so on) and the security-guidance plugin.

## Checks

```sh
./check.sh
```

Runs every test suite: post-install, the commit hook, the harness installer
and the OpenCode plugin (needs `node`). No root and no network needed. Run it
before every commit.

## Personal data

Nothing personal is committed. Values such as paths, serials or tokens go in
`.env` (ignored by git); [.env.example](.env.example) lists the names.

## History

`harness/` and `setup/` came from the former `AGENTS.md` and `SETUP.md`
repos, imported with their full history (`git log -- harness/`).
Changes are listed in [CHANGELOG.md](CHANGELOG.md).

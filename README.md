# dotfiles

Post-install script and configuration for an Arch Linux + Hyprland machine.
Projects with a life of their own live in their own repos, and the script
installs them.

## Layout

| Folder | What it is |
|--------|------------|
| [post-install/](post-install/) | `post-install.sh`: packages, Limine + snapper, btrfs upkeep, tuning, Hyprland, theme, remote access. `own-projects.sh` installs the projects below, `files/` holds the files it installs and `tests/` checks it all. |
| [docs/](docs/) | [STATUS.md](docs/STATUS.md) (what works) and [PITFALLS.md](docs/PITFALLS.md) (bugs found and the rule each one left). |

## New machine

On a fresh Arch install, as your normal user (sudo is asked per step):

```sh
git clone https://github.com/klockmt/dotfiles.git
cd dotfiles
DRY_RUN=1 post-install/post-install.sh   # see what would change
post-install/post-install.sh
```

It also installs these projects:

| Project | What it does | On |
|---------|--------------|----|
| [tuned-next](https://github.com/klockmt/tuned-next) | four power profiles for tuned and the power slider | every machine |
| [ryzen-klock](https://github.com/klockmt/ryzen-77735hs-klock) | watt limits that follow the active tuned profile | Ryzen 7 7735HS only |
| [ideactl](https://github.com/klockmt/ideactl) | terminal panel for the laptop, with fan control | IdeaPad Slim 3 15ARP10 only |
| [lyks](https://github.com/klockmt/lyks) | disk passphrase screen and login screen, instead of ly | every machine |
| [klock-harness](https://github.com/klockmt/klock-harness) | AI setup for OpenCode | every machine |

On a Ryzen 7 7735HS the script asks which of the first two to install: both
(the default), or one of them. `POWER_TOOLS=both`, `tuned-next` or
`ryzen-klock` answers ahead. The keys `Super+F5` to `Super+F8` switch the
profiles of tuned-next, so they do nothing without it.

On a Ryzen 7 7735HS it also downloads a local model for OpenCode, LFM2.5 8B
(4.8 GB). It starts on the first request and frees its memory after 10 idle minutes.

lyks takes over at the next boot. `linux-lts`, if you install it, keeps the plain prompt,
as a way in if lyks fails; `sudo lyks setup --undo` brings the old login screen
back.

klock-harness uses your own global rules when `KLOCK_HARNESS_AGENTS` is the path
of a rules file, or when one is at `~/Projects/config/AGENTS.md/AGENTS.md`;
otherwise it installs its example. To change it later, run the installer again:

```sh
npx klock-harness --tools --tailscale --agents path/to/AGENTS.md
```

## Checks

```sh
./check.sh
```

Runs every test. It needs no root and no network. Run it before every commit.

## Personal data

Nothing personal is committed. Values such as paths, serials or tokens go in
`.env` (ignored by git); [.env.example](.env.example) lists the names.

Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## License

MIT, see [LICENSE](LICENSE).

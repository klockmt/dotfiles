# Changelog

All notable changes to this repo are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- `harness/install.sh` links the global agent rules, the commit-style skill
  and the commit hook into `~/.claude`, with `DRY_RUN=1` and backups of
  anything it replaces.
- `harness/install.sh` also links OpenCode's global rules
  (`~/.config/opencode/AGENTS.md`) to the same `harness/AGENTS.md`.
- `post-install.sh` runs the harness installer as a user step.
- `check.sh` runs every test suite in the repo.
- `harness/` and `setup/` imported from the former `AGENTS.md` and `SETUP.md`
  repos, with their history.

### Changed

- The repo holds only versioned files; the copy of the old home directory
  moved out, and `.gitignore` ignores by rule instead of an allowlist.
- The commit-rules pointer in `harness/AGENTS.md` names its path in this repo.

### Fixed

- The commit-style skill and the commit hook are installed and registered;
  before, the rules in `AGENTS.md` never reached Claude Code.

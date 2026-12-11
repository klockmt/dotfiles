# Pitfalls

Bugs found, why they happened, and the rule each one left. Add a row when a
bug is fixed.

| Symptom | Cause | Rule | Test |
|---------|-------|------|------|
| Commit rules never reached Claude Code: `AGENTS.md` said a hook loads them, but no commit was ever denied. | `~/.claude/skills/commit-style` did not exist and `settings.json` had no hooks; the harness was copied by hand and the links were never made. | Install the harness only through `harness/install.sh`; never copy its files into `~/.claude` by hand. | `harness/hooks/test-commit-rules.sh` ("AGENTS.md skill pointer resolves"), `harness/tests/test-install.sh` |
| The playwright MCP server never worked, in Claude Code or OpenCode. | `npx` was missing (only `nodejs` was installed), and `@playwright/mcp` looks for Google Chrome in `/opt/google/chrome`, while this setup has Chromium. | `post-install.sh` installs `npm` and `chromium`; both agents start the server with `PLAYWRIGHT_MCP_EXECUTABLE_PATH=/usr/bin/chromium` and `PLAYWRIGHT_MCP_HEADLESS=true`. | `post-install/tests/test-post-install.sh` ("npm", "chromium"), `harness/tests/test-install.sh` ("playwright: …") |
| While testing OpenCode with `--auto`, the agent ran `sudo` on its own to work around the missing browser. | `--auto` approves every tool call, and `AGENTS.md` tells agents how to get root. | Test agents with `--auto` only in a throwaway repo, with a `sudo` that always fails first in `PATH`. | Manual (see the OpenCode row in STATUS.md). |
| A skill works in Claude Code but OpenCode does not list it (`claude-wrapped`). | Its `argument-hint: [path …] [--year 2026]` is invalid YAML (a value starting with `[`); Claude Code accepts it, OpenCode drops the skill. | Quote frontmatter values that start with `[` or `{`. | None: that skill is not in this repo. |
| `harness/install.sh` rewrote `settings.json` on every run, and `DRY_RUN=1` kept saying it would register the hook. | In `[[ $a == $(cmd) ]]` the unquoted right side is a glob pattern; the `[` `]` in JSON made identical text compare as different. | Quote both sides of `==` in `[[ ]]` when comparing text, not patterns. | `harness/tests/test-install.sh` ("dry run after install has nothing to do", "second run leaves settings.json unwritten") |

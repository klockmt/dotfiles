# Status

What works, since when, and the evidence. Update it in the same change that
verifies a feature.

| Feature | Since | Evidence |
|---------|-------|----------|
| `./check.sh` runs all suites (post-install, commit hook, harness install, setup Python) | 2026-12-11 | All four suites pass on Arch Linux, kernel 7.3.8. |
| `harness/install.sh` links `~/.claude/CLAUDE.md` and `~/.claude/skills/commit-style` to the repo and registers the commit hook | 2026-12-11 | `harness/tests/test-install.sh` (throwaway HOME). On the real machine: `readlink` shows both links in the repo and `jq .hooks ~/.claude/settings.json` shows the hook. A second run and a `DRY_RUN=1` run change nothing. |
| `harness/install.sh` links OpenCode's global rules (`~/.config/opencode/AGENTS.md`) to `harness/AGENTS.md` | 2026-12-11 | `harness/tests/test-install.sh`. On the real machine, with OpenCode v2.5.0: `readlink` shows the link in the repo, and `opencode debug paths` confirms `~/.config/opencode` as the config folder. Not yet checked in an OpenCode session. |
| OpenCode commit plugin (`harness/opencode/plugins/commit-rules`) | 2026-12-11 | `harness/tests/test-opencode-plugin.mjs`. In a real OpenCode 2.5.0 session (model `opencode/big-pickle`), `git commit -m "add a"` was refused with the rules and redone as `chore: add a`. |
| OpenCode: context7 and playwright MCP, Claude plugin skills, global rules | 2026-12-11 | Same session, with the installed `~/.config/opencode/opencode.json`: playwright opened example.com ("Example Domain"), context7 resolved `react` to `/reactjs/react.dev`, the humanizer skill was listed, and the agent answered in Portuguese as `AGENTS.md` asks. |
| Playwright MCP runs on the system Chromium, headless | 2026-12-11 | Started directly with a minimal MCP client: fails with the default settings (Chrome not found), opens example.com with the `harness/claude/settings.json` environment. Claude Code picks it up in its next session; not yet checked there. |
| Commit hook active in Claude Code | 2026-12-11 | In the same session, right after the install, the first `git commit` was denied with the commit rules as the reason. The retry went through. |
| `post-install.sh` installs the harness (`setup_harness`) | 2026-12-11 | `post-install/tests/test-post-install.sh` checks the step in a dry run, with no sudo, and that `main` calls it. |
| `post-install.sh` dry runs (`PORTABLE=0` and `1`) | 2026-12-06 | `post-install/tests/test-post-install.sh`. |

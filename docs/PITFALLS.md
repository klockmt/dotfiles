# Pitfalls

Bugs found, why they happened, and the rule each one left. Add a row when a
bug is fixed.

| Symptom | Cause | Rule | Test |
|---------|-------|------|------|
| Commit rules never reached Claude Code: `AGENTS.md` said a hook loads them, but no commit was ever denied. | `~/.claude/skills/commit-style` did not exist and `settings.json` had no hooks; the harness was copied by hand and the links were never made. | Install the harness only through `harness/install.sh`; never copy its files into `~/.claude` by hand. | `harness/hooks/test-commit-rules.sh` ("AGENTS.md skill pointer resolves"), `harness/tests/test-install.sh` |
| `harness/install.sh` rewrote `settings.json` on every run, and `DRY_RUN=1` kept saying it would register the hook. | In `[[ $a == $(cmd) ]]` the unquoted right side is a glob pattern; the `[` `]` in JSON made identical text compare as different. | Quote both sides of `==` in `[[ ]]` when comparing text, not patterns. | `harness/tests/test-install.sh` ("dry run after install has nothing to do", "second run leaves settings.json unwritten") |

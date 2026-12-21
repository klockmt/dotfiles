#!/usr/bin/env bash
# Runs every test suite in the repo. Run before each commit and push: ./check.sh
# Needs no root, and no network once cargo has fetched token-eco's two dependencies.
set -uo pipefail
cd "$(dirname "$0")" || exit 1

failed=()
suite() {   # suite NAME COMMAND...
    local name=$1; shift
    printf '\n### %s\n' "$name"
    if "$@"; then return 0; fi
    failed+=("$name")
}

suite "post-install"        bash post-install/tests/test-post-install.sh
suite "harness: commit hook" bash harness/hooks/test-commit-rules.sh
suite "harness: install"    bash harness/tests/test-install.sh
suite "harness: opencode plugin" node harness/tests/test-opencode-plugin.mjs
suite "harness: token-eco plugin" node harness/tests/test-opencode-token-eco.mjs
suite "harness: token-eco program" bash -c 'cd harness/token-eco && cargo fmt --check && cargo clippy --quiet --locked --all-targets -- -D warnings && cargo test --quiet --locked'
suite "harness: token-eco bench" node harness/tests/test-token-eco-bench.mjs

echo
if (( ${#failed[@]} == 0 )); then echo "check: all suites passed"; exit 0; fi
printf 'check: FAILED: %s\n' "${failed[@]}"
exit 1

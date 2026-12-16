#!/usr/bin/env bash
# Checks the round flow no script can run for the session (code-review §G13): each topic reviewer checks its own
# block with verify-topic-blocks.sh --own-block before returning, the session locks the repo before it dispatches
# the topic reviewers, puts the block format first in every brief, and sends a failed block back to its own
# reviewer; the hook that holds the lock is registered. The lock itself is tested in guard-review-walk.test.sh.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
reviewer="$plugin_dir/agents/reviewer.md"

failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# shellcheck disable=SC2016  # backticks are literal Markdown
grep -q 'verify-topic-blocks.sh" \[--later-round\] --own-block --stdin --topics' "$reviewer" || fail "§G13 the reviewer pipes its own blocks into verify-topic-blocks.sh --own-block --stdin before it returns"
grep -q 'scratch folder' "$reviewer" && fail "L3 the reviewer writes no scratch folder while the lock holds"
grep -q 'Save every returned block with .*save-topic-blocks.sh' "$plugin_dir/skills/code-review/SKILL.md" || fail "§G11 the session saves every returned block with the script, never by typing it out"
[ "$(wc -c < "$reviewer")" -le 8000 ] || fail "the reviewer agent body is over 8000 bytes"
# shellcheck disable=SC2016
grep -q 'review-lock.sh" start <round-dir> <repo-root>' "$plugin_dir/skills/code-review/SKILL.md" || fail "§G13 the dispatch step locks the repo before the topic reviewers run"
# shellcheck disable=SC2016
grep -q 'put the block format first in every brief' "$plugin_dir/skills/code-review/SKILL.md" || fail "§G13 the dispatch step puts the block format in every brief"
grep -q 'regraded on the same saved diff, never a new round 1' "$plugin_dir/skills/code-review/SKILL.md" || fail "§G13 a failed block goes back to its own reviewer"
grep -qE '^- \[ \] §G13 ' "$plugin_dir/skills/code-review/references/detail.md" || fail "§G13 box missing from the detail"
grep -qE '^- \[ \] §G13 ' "$plugin_dir/skills/code-review/SKILL.md" || fail "§G13 box missing from the checklist"
grep -q 'guard-review-walk.sh' "$plugin_dir/hooks/hooks.json" || fail "the hook that denies edits while the lock exists is registered"
grep -q '"matcher": "Bash|Write|Edit|MultiEdit|REPL"' "$plugin_dir/hooks/hooks.json" || fail "the lock hook covers the edit tools, Bash and REPL"

[ "$failures" -eq 0 ] && echo "ok   review round steps"
exit "$failures"

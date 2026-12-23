#!/usr/bin/env bash
# Tests scripts/check-stop-hooks.sh in a throwaway repo: a Stop or SubagentStop hook fails, in any
# plugin and of any type; other events and empty groups pass; an unreadable hooks.json fails.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/check-stop-hooks.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
passes=0
failures=0
pass() { echo "ok   $1"; passes=$((passes + 1)); }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

last_output=""
expect_verdict() {
  local expectation=$1 label=$2 actual=pass
  last_output=$(bash "$script" "$repo" 2>&1) || actual=fail
  if [ "$actual" = "$expectation" ]; then pass "$label"; else fail "$label (expected $expectation, got $actual: $last_output)"; fi
}
expect_output() {
  case "$last_output" in
    *"$2"*) pass "$1" ;;
    *) fail "$1 (no \"$2\" in: $last_output)" ;;
  esac
}
# write_hooks <plugin> <hooks.json text>
write_hooks() { mkdir -p "$repo/plugins/$1/hooks"; printf '%s\n' "$2" > "$repo/plugins/$1/hooks/hooks.json"; }
hook='{"hooks": [{"type": "command", "command": "x.sh"}]}'

expect_verdict pass "no plugin with hooks passes"
write_hooks shop "{\"hooks\": {\"PreToolUse\": [$hook], \"UserPromptSubmit\": [$hook], \"PostToolUse\": [$hook]}}"
expect_verdict pass "hooks on other events pass"
write_hooks shop "{\"hooks\": {\"Stop\": [$hook]}}"
expect_verdict fail "a Stop hook fails"
expect_output "the failure names the plugin and event" "shop: has a Stop hook"
expect_output "it says where to put the check instead" "PreToolUse on that action"
write_hooks shop "{\"hooks\": {\"SubagentStop\": [$hook]}}"
expect_verdict fail "a SubagentStop hook fails"
write_hooks shop '{"hooks": {"Stop": [{"hooks": [{"type": "prompt", "prompt": "Did you finish?"}]}]}}'
expect_verdict fail "a prompt hook on Stop fails"
write_hooks shop '{"hooks": {"Stop": [{"matcher": "x"}]}}'
expect_verdict pass "a Stop group with no hooks passes"
write_hooks shop '{"description": "no hooks here"}'
expect_verdict pass "a hooks.json with no hooks key passes"
write_hooks storefront "{\"hooks\": {\"Stop\": [$hook]}}"
expect_verdict fail "a second plugin is checked too"
expect_output "and named" "storefront: has a Stop hook"
write_hooks storefront '{not json'
expect_verdict fail "a malformed hooks.json fails"
expect_output "the failure says it cannot be read" "storefront: hooks.json cannot be read"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

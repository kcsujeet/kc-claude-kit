#!/usr/bin/env bash
# Tests hooks/guard-headed-browser.sh: a visible browser launch is denied when the session has the built-in
# browser tools (its transcript names them), and allowed with none, headless, or the person's own word.
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
guard=$plugin_dir/hooks/guard-headed-browser.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }

printf '{"type":"system","tools":["mcp__Claude_Browser__browser_batch","Bash"]}\n' > "$work_dir/with-pane.jsonl"
printf '{"type":"system","tools":["Bash","Read"]}\n' > "$work_dir/no-pane.jsonl"

run_guard() { jq -n --arg tool "$1" --arg key "$2" --arg text "$3" --arg transcript "$4" \
  '{hook_event_name: "PreToolUse", tool_name: $tool, transcript_path: $transcript, tool_input: {($key): $text}}' | bash "$guard"; }
expect_denied() {
  local label=$1 output
  shift
  output=$(run_guard "$@")
  if grep -q '"permissionDecision": "deny"' <<< "$output" && grep -q 'tool-results' <<< "$output"; then ok "$label"; else fail "$label"; fi
}
expect_allowed() {
  local label=$1 output
  shift
  output=$(run_guard "$@")
  if [ -z "$output" ]; then ok "$label"; else fail "$label: $output"; fi
}

pane=$work_dir/with-pane.jsonl
none=$work_dir/no-pane.jsonl
expect_denied "headless: false in a node command is denied with the pane" Bash command "node -e \"chromium.launch({ headless: false })\"" "$pane"
expect_denied "--headed is denied with the pane" Bash command "node walk.mjs --headed http://localhost:3000" "$pane"
expect_denied "headless=False in python is denied with the pane" Bash command "python3 -c 'p.chromium.launch(headless=False)'" "$pane"
expect_denied "a Chrome start through open is denied with the pane" Bash command "open -a \"Google Chrome\" http://localhost:3000" "$pane"
expect_denied "a chromium start with no --headless is denied with the pane" Bash command "chromium http://localhost:3000" "$pane"
expect_denied "a script written with headless: false is denied with the pane" Write content "const b = await chromium.launch({ headless: false })" "$pane"
expect_denied "an edit that sets headless false is denied with the pane" Edit new_string "headless: false," "$pane"
expect_allowed "a script that only checks for the flag is allowed" Write content "if (args.includes('--headed')) deny()" "$pane"
expect_allowed "a shell script that greps for the flag is allowed" Write content "grep -Eq -- '--headed' <<< \"\$text\"" "$pane"
expect_allowed "a command whose quoted message mentions the flag is allowed" Bash command "git commit -m \"guard: block --headed launches\"" "$pane"
# shellcheck disable=SC2016  # REPL code with a literal dollar-backtick
expect_denied "REPL code that runs a shell command with the flag is denied with the pane" REPL code 'await $`node walk.mjs --headed`' "$pane"
# shellcheck disable=SC2016  # REPL code with a literal dollar-backtick
expect_allowed "REPL code that only writes a file mentioning the flag is allowed" REPL code 'write("guard.sh", "grep -- --headed")' "$pane"
expect_allowed "the same launch is allowed in a session without the pane" Bash command "node walk.mjs --headed" "$none"
expect_allowed "headless: true is allowed with the pane" Bash command "node -e \"chromium.launch({ headless: true })\"" "$pane"
expect_allowed "chromium --headless is allowed with the pane" Bash command "chromium --headless --screenshot http://localhost:3000" "$pane"
expect_allowed "the person's own word lets a visible browser through" Bash command "KC_HEADED_BROWSER_OK=1 node walk.mjs --headed" "$pane"
output=$(jq -n --arg transcript "$pane" '{hook_event_name: "PreToolUse", tool_name: "Write", transcript_path: $transcript, tool_input: {file_path: "plugins/x/tests/walk.test.sh", content: "headless: false"}}' | bash "$guard")
if [ -z "$output" ]; then ok "a test file that mentions headless: false is allowed"; else fail "a test file that mentions headless: false is allowed"; fi
expect_allowed "an unrelated command is allowed" Bash command "npm test" "$pane"
expect_allowed "a missing transcript allows" Bash command "node walk.mjs --headed" "$work_dir/missing.jsonl"
expect_allowed "another tool is allowed" Read file_path "walk.mjs --headed" "$pane"

[ "$failures" -eq 0 ] && echo "ok   guard-headed-browser" || exit 1

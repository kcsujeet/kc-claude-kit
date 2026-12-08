#!/usr/bin/env bash
# Tests scripts/remind-session-folder.sh (kc-process:do-a-task §DT13): an edit to a file in a repo other than the session's folder
# tells Claude to move the session there and say so in one line, once per session and repo.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
hook="$(dirname "$tests_dir")/scripts/remind-session-folder.sh"
require_jq
export KC_STATE_DIR="$work_dir/state"

workspace="$work_dir/workspace"
mkdir -p "$workspace"
for repo_name in storefront storefront-abc-1; do
  git init -q -b main "$workspace/$repo_name"
done
mkdir -p "$workspace/storefront/src" "$workspace/storefront-abc-1/src"

# Runs the hook for an edit of <file> by session <id> whose folder is <session dir>.
run_hook() {
  jq -cn --arg file "$1" --arg cwd "$2" --arg id "${3:-s1}" '{tool_name:"Edit",tool_input:{file_path:$file},cwd:$cwd,session_id:$id}' | bash "$hook"
}

output=$(run_hook "$workspace/storefront-abc-1/src/cart.ts" "$workspace")
expect_contains "§DT13: a session above the repos is told to move into the edited worktree" "Move the session into $(cd "$workspace/storefront-abc-1" && pwd -P)" "$output"
expect_contains "and to tell the person in one line" "tell the person in one line: Moved this session into" "$output"
expect_eq "it says it once per session and repo" "" "$(run_hook "$workspace/storefront-abc-1/src/order.ts" "$workspace")"
expect_contains "another session is told again" "Move the session into" "$(run_hook "$workspace/storefront-abc-1/src/cart.ts" "$workspace" s2)"
expect_contains "a session in one checkout editing another checkout is told" "Move the session into $(cd "$workspace/storefront-abc-1" && pwd -P)" "$(run_hook "$workspace/storefront-abc-1/src/cart.ts" "$workspace/storefront" s3)"
expect_eq "a session already in the edited repo is not told" "" "$(run_hook "$workspace/storefront/src/cart.ts" "$workspace/storefront/src" s4)"
expect_eq "a file outside any repo is not told" "" "$(run_hook "$work_dir/notes/todo.md" "$workspace" s5)"
expect_eq "a payload with no file is not told" "" "$(jq -cn --arg cwd "$workspace" '{tool_input:{},cwd:$cwd}' | bash "$hook")"

finish

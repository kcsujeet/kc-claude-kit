#!/usr/bin/env bash
# Tests scripts/guard-review-walk.sh (PreToolUse on Write, Edit, MultiEdit and Bash), code-review §G8:
# QA walks once, after the review is settled. A walk receipt written into a self-correct round folder is
# refused while the content has no clean self-correct record, and accepted once it has one; a standalone
# review's receipt (no pass folder) and every other write pass.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
scripts_dir="$(dirname "$tests_dir")/scripts"
guard="$scripts_dir/guard-review-walk.sh"
record_script="$(dirname "$(dirname "$tests_dir")")/kc-process/scripts/self-correct-record.sh"
require_jq

export KC_SELF_CORRECT_DIR=$work_dir/records
mkdir -p "$KC_SELF_CORRECT_DIR"
repo_dir=$work_dir/repo
mkdir -p "$repo_dir"
git -C "$repo_dir" init -q
printf 'total = 1\n' > "$repo_dir/shop.rb"
run_git_in "$repo_dir" add shop.rb
run_git_in "$repo_dir" commit -q -m base
tree=$(cd "$repo_dir" && bash "$scripts_dir/tree-hash.sh")
round_dir=$work_dir/kc-pass-x/round-1
mkdir -p "$round_dir"

# Runs the guard on <payload>; prints deny or allow, and keeps the reply in last-output.
run_payload() {
  local guard_output
  guard_output=$(printf '%s' "$1" | bash "$guard")
  printf '%s' "$guard_output" > "$work_dir/last-output"
  if printf '%s' "$guard_output" | grep -q '"permissionDecision":"deny"'; then echo deny; else echo allow; fi
}
run_write() {
  run_payload "$(jq -cn --arg path "$1" --arg cwd "$repo_dir" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "Write", tool_input: {file_path: $path, content: "x"}}')"
}
run_bash_command() {
  run_payload "$(jq -cn --arg command "$1" --arg cwd "$repo_dir" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "Bash", tool_input: {command: $command}}')"
}
write_record() {
  printf 'tree=%s\nclean=%s\n' "$tree" "$1" > "$KC_SELF_CORRECT_DIR/$tree"
}

expect_eq "§G8 no record: a walk receipt in a pass round is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
expect_contains "§G8 the denial says the walk comes after the review is settled" "after the review is settled" "$(cat "$work_dir/last-output")"
expect_eq "§G8 no record: a Bash redirect into the round's receipt is refused" deny "$(run_bash_command "printf 'x' > $round_dir/walk-receipt.tsv")"
write_record no
expect_eq "§G8 an open record (a finding or decision open): the receipt is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
write_record yes
expect_eq "§G8 a clean record for the content: the receipt is accepted" allow "$(run_write "$round_dir/walk-receipt.tsv")"
expect_eq "§G8 a clean record: the Bash redirect is accepted" allow "$(run_bash_command "printf 'x' > $round_dir/walk-receipt.tsv")"
printf 'total = 2\n' > "$repo_dir/shop.rb"
expect_eq "§G8 content changed after the clean record: the receipt is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
rm -f "$KC_SELF_CORRECT_DIR/$tree"

expect_eq "§G8 a standalone review folder (no pass round) walks after its report: not held" allow "$(run_write "$work_dir/kc-review-abc/walk-receipt.tsv")"
expect_eq "another file in the round is not held" allow "$(run_write "$round_dir/notes.txt")"
expect_eq "a command that only reads the receipt is not held" allow "$(run_bash_command "cat $round_dir/walk-receipt.tsv")"
expect_eq "a reviewer dispatch is no longer held by the walk" allow "$(run_payload "$(jq -cn '{hook_event_name: "PreToolUse", tool_name: "Agent", tool_input: {subagent_type: "kc-reviewer:reviewer", prompt: "grade naming"}}')")"
expect_eq "verify-topic-blocks.sh is no longer held by the walk" allow "$(run_bash_command "bash scripts/verify-topic-blocks.sh $round_dir .")"
expect_eq "a Stop payload prints nothing" "" "$(jq -cn '{hook_event_name: "Stop"}' | bash "$guard")"
expect_eq "the kc-process record script the guard calls exists" yes "$([ -f "$record_script" ] && echo yes || echo no)"

finish

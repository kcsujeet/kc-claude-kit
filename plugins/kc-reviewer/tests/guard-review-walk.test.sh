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
  if grep -q '"permissionDecision":"deny"' <<< "$guard_output"; then echo deny; else echo allow; fi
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

# --- §G13 the edit lock: no edit in the repo under review while topic reviewers run ----------------
lock_script="$scripts_dir/review-lock.sh"
export KC_REVIEW_LOCK_ROOT=$work_dir
mkdir -p "$repo_dir/src" "$work_dir/notes"
expect_eq "§G13 no lock: an edit in the repo passes" allow "$(run_write "$repo_dir/shop.rb")"
expect_eq "§G13 no lock: a redirect into the repo passes" allow "$(run_bash_command "printf 'x' > shop.rb")"
bash "$lock_script" start "$round_dir" "$repo_dir" > /dev/null
expect_eq "§G13 the lock file is written in the round folder" yes "$([ -f "$round_dir/review.lock" ] && echo yes || echo no)"
expect_eq "§G13 locked: the Write tool in the repo is denied" deny "$(run_write "$repo_dir/shop.rb")"
expect_contains "§G13 the denial says reviewers are grading and what lifts the lock" "verify-topic-blocks.sh passes" "$(cat "$work_dir/last-output")"
expect_eq "§G13 locked: a new file in the repo is denied" deny "$(run_write "$repo_dir/src/new.rb")"
expect_eq "§G13 locked: a path with .. back into the repo is denied" deny "$(run_write "$repo_dir/src/../shop.rb")"
expect_eq "§G13 locked: the Edit tool in the repo is denied" deny "$(run_payload "$(jq -cn --arg path "$repo_dir/shop.rb" --arg cwd "$repo_dir" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "Edit", tool_input: {file_path: $path, old_string: "a", new_string: "b"}}')")"
expect_eq "§G13 locked: a write outside the repo (a note) passes" allow "$(run_write "$work_dir/notes/n.md")"
expect_eq "§G13 locked: a write in the pass folder passes" allow "$(run_write "$round_dir/verdicts/naming.txt")"
expect_eq "§G13 locked: a redirect into the repo is denied" deny "$(run_bash_command "printf 'x' > shop.rb")"
expect_eq "§G13 locked: an append by absolute path is denied" deny "$(run_bash_command "echo x >> $repo_dir/shop.rb")"
expect_eq "§G13 locked: tee into the repo is denied" deny "$(run_bash_command "echo x | tee src/a.rb")"
expect_eq "§G13 locked: sed -i on a repo file is denied" deny "$(run_bash_command "sed -i.bak 's/1/2/' shop.rb")"
expect_eq "§G13 locked: rm in the repo is denied" deny "$(run_bash_command "rm shop.rb")"
expect_eq "§G13 locked: mv into the repo is denied" deny "$(run_bash_command "mv $work_dir/notes/n.md $repo_dir/n.md")"
expect_eq "§G13 locked: cp into the repo is denied" deny "$(run_bash_command "cp $work_dir/notes/n.md src/n.md")"
expect_eq "§G13 locked: git checkout in the repo is denied" deny "$(run_bash_command "git checkout -- shop.rb")"
expect_eq "§G13 locked: git -C <repo> reset is denied" deny "$(run_bash_command "git -C $repo_dir reset --hard")"
expect_eq "§G13 locked: a write in a chain after a read is denied" deny "$(run_bash_command "cat shop.rb && echo x > src/b.rb")"
expect_eq "§G13 locked: a redirect to the pass folder passes" allow "$(run_bash_command "bash gather.sh > $round_dir/out.txt 2>&1")"
expect_eq "§G13 locked: redirect to /dev/null and 2>&1 pass" allow "$(run_bash_command "git diff main > /dev/null 2>&1")"
expect_eq "§G13 locked: reads in the repo pass" allow "$(run_bash_command "cat shop.rb && grep -n total shop.rb && git diff && git log -1 && git show HEAD:shop.rb")"
expect_eq "§G13 locked: cp out of the repo passes" allow "$(run_bash_command "cp shop.rb $work_dir/notes/shop.rb")"
expect_eq "§G13 locked: sed without -i passes" allow "$(run_bash_command "sed -n 1p shop.rb")"
expect_eq "§G13 locked: a write in another repo passes" allow "$(printf '%s' "$(jq -cn --arg cwd "$work_dir/notes" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "Bash", tool_input: {command: "echo x > a.txt"}}')" | bash "$guard" | grep -q deny && echo deny || echo allow)"
expect_eq "§G13 the person's skip token in the command passes" allow "$(run_bash_command "KC_REVIEW_LOCK_SKIP=1 git checkout -- shop.rb")"
expect_eq "§G13 the lock script's lift is refused without the token" 1 "$(bash "$lock_script" lift "$round_dir" > /dev/null 2>&1; echo $?)"
expect_eq "§G13 a lift with the token removes the lock" yes "$(KC_REVIEW_LOCK_SKIP=1 bash "$lock_script" lift "$round_dir" > /dev/null; [ -f "$round_dir/review.lock" ] && echo no || echo yes)"
expect_eq "§G13 lifted: an edit in the repo passes again" allow "$(run_write "$repo_dir/shop.rb")"
bash "$lock_script" start "$round_dir" "$repo_dir" > /dev/null
expect_eq "§G13 a lock in a standalone review folder holds too" deny "$(mkdir -p "$work_dir/kc-review-abc"; mv "$round_dir/review.lock" "$work_dir/kc-review-abc/review.lock"; run_write "$repo_dir/shop.rb")"
rm -f "$work_dir/kc-review-abc/review.lock"

finish

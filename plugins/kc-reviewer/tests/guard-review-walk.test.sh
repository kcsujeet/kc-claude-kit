#!/usr/bin/env bash
# Tests scripts/guard-review-walk.sh (PreToolUse on Write, Edit, MultiEdit, Bash and REPL), code-review §G8:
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
flag_script="$scripts_dir/qa-flag.sh"
require_jq

# The walk flag's folder: a test never touches the real one.
export KC_QA_DIR=$work_dir/qa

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
get_flag_state() { bash "$flag_script" status --dir "$repo_dir" || true; }

expect_eq "§G8 no record: a walk receipt in a pass round is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
expect_contains "§G8 the denial says the walk comes after the review is settled" "only after a settled code review" "$(cat "$work_dir/last-output")"
expect_eq "§G8 no record: a Bash redirect into the round's receipt is refused" deny "$(run_bash_command "printf 'x' > $round_dir/walk-receipt.tsv")"
write_record no
expect_eq "§G8 an open record (a finding or decision open): the receipt is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
write_record yes
expect_eq "walk flag: a clean record but the flag still off: the receipt is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
expect_contains "walk flag: the denial is the agreed message" "QA walks run only after a settled code review, and the walk switch for this checkout is off. Turn it on with kc-reviewer's qa-flag.sh: on --own after your own change's clean record, or on --report <report> after a teammate's review. It names each finding not yet settled; settle those, and never ask the person to allow the walk." "$(cat "$work_dir/last-output")"
expect_eq "walk flag: the Bash redirect is refused too while the flag is off" deny "$(run_bash_command "printf 'x' > $round_dir/walk-receipt.tsv")"
bash "$flag_script" on --own --dir "$repo_dir" > /dev/null
expect_eq "§G8 a clean record and the flag on: the receipt is accepted" allow "$(run_write "$round_dir/walk-receipt.tsv")"
expect_eq "walk flag: the receipt ended the walk, the flag is off" off "$(get_flag_state)"
expect_eq "walk flag: a second receipt is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
bash "$flag_script" on --own --dir "$repo_dir" > /dev/null
expect_eq "§G8 a clean record: the Bash redirect is accepted" allow "$(run_bash_command "printf 'x' > $round_dir/walk-receipt.tsv")"
bash "$flag_script" on --own --dir "$repo_dir" > /dev/null
printf 'total = 2\n' > "$repo_dir/shop.rb"
expect_eq "§G8 content changed after the clean record: the receipt is refused" deny "$(run_write "$round_dir/walk-receipt.tsv")"
expect_contains "§SC3 the denial says to settle what is open" "Settle each one (fix it, drop it with its reason, or move it" "$(cat "$work_dir/last-output")"
expect_eq "walk flag: the person's allow on an open record lets the receipt through" allow "$(
  bash "$flag_script" off --walked --dir "$repo_dir" > /dev/null
  { typed_entry "walk it"; typed_entry "allow QA walk"; } > "$work_dir/allow-transcript.jsonl"
  bash "$flag_script" on --person --transcript "$work_dir/allow-transcript.jsonl" --dir "$repo_dir" > /dev/null
  run_write "$round_dir/walk-receipt.tsv")"
rm -f "$KC_SELF_CORRECT_DIR/$tree"
printf 'total = 1\n' > "$repo_dir/shop.rb"

# A standalone review (a teammate's PR): the flag comes on from its finished report.
expect_eq "walk flag: a standalone review's receipt is refused while the flag is off" deny "$(run_write "$work_dir/kc-review-abc/walk-receipt.tsv")"
write_good_report "$work_dir/report.md"
bash "$flag_script" on --report "$work_dir/report.md" --dir "$repo_dir" > /dev/null
expect_eq "§G8 a standalone review folder (no pass round) walks after its report: not held" allow "$(run_write "$work_dir/kc-review-abc/walk-receipt.tsv")"

# Only qa-flag.sh moves the flag: a write or a deletion of its state by any other route is refused.
bash "$flag_script" on --report "$work_dir/report.md" --dir "$repo_dir" > /dev/null
flag_path=$(ls "$KC_QA_DIR"/allowed-*)
expect_eq "walk flag: the Write tool on the flag file is refused" deny "$(run_write "$flag_path")"
expect_contains "walk flag: the denial names qa-flag.sh" "moved only by qa-flag.sh" "$(cat "$work_dir/last-output")"
expect_eq "walk flag: rm of the flag file is refused" deny "$(run_bash_command "rm -f $flag_path")"
# shellcheck disable=SC2016 # the variable is part of the command under test
expect_eq "walk flag: rm through the folder's variable is refused" deny "$(run_bash_command 'rm -f $KC_QA_DIR/allowed-x')"
expect_eq "walk flag: a redirect into the folder is refused" deny "$(run_bash_command "printf 'by=own' > $KC_QA_DIR/allowed-x")"
expect_eq "walk flag: touch of a new flag file is refused" deny "$(run_bash_command "touch $KC_QA_DIR/allowed-new")"
expect_eq "walk flag: a REPL write of the flag file is refused" deny "$(run_payload "$(jq -cn --arg code "await write('$flag_path', 'by=own')" --arg cwd "$repo_dir" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "REPL", tool_input: {code: $code}}')")"
expect_eq "walk flag: moving it with qa-flag.sh is not held" allow "$(run_bash_command "bash $flag_script off --walked")"
expect_eq "walk flag: reading the flag file is not held" allow "$(run_bash_command "cat $flag_path")"
expect_eq "another file in the round is not held" allow "$(run_write "$round_dir/notes.txt")"
expect_eq "a command that only reads the receipt is not held" allow "$(run_bash_command "cat $round_dir/walk-receipt.tsv")"
expect_eq "a reviewer dispatch is no longer held by the walk" allow "$(run_payload "$(jq -cn '{hook_event_name: "PreToolUse", tool_name: "Agent", tool_input: {subagent_type: "kc-reviewer:reviewer", prompt: "grade naming"}}')")"
expect_eq "verify-topic-blocks.sh is no longer held by the walk" allow "$(run_bash_command "bash scripts/verify-topic-blocks.sh $round_dir .")"
expect_eq "a Stop payload prints nothing" "" "$(jq -cn '{hook_event_name: "Stop"}' | bash "$guard")"
expect_eq "the kc-process record script the guard calls exists" yes "$([ -f "$record_script" ] && echo yes || echo no)"

# --- §G13 the edit lock: no edit in the repo under review while topic reviewers run ----------------
lock_script="$scripts_dir/review-lock.sh"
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
# A session editing through the REPL tool's write( and edit( is held like one editing through Bash; the lock names one
# checkout, so another worktree of the repo is never held.
run_repl() {
  run_payload "$(jq -cn --arg code "$1" --arg cwd "${2:-$repo_dir}" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "REPL", tool_input: {code: $code}}')"
}
git -C "$repo_dir" worktree add -q "$work_dir/other-wt" -b other-wt
expect_eq "tweak 2: locked: a REPL write( into the repo is denied" deny "$(run_repl "await write('$repo_dir/shop.rb', 'x')")"
expect_contains "tweak 2: the denial says a round is open and what to do" "A review round is open. Note this change and build it after the round ends." "$(cat "$work_dir/last-output")"
expect_contains "tweak 2: the denial says other routes are caught" "Don't work around this. Any other route is caught." "$(cat "$work_dir/last-output")"
expect_eq "tweak 2: locked: a REPL edit( by a relative path is denied" deny "$(run_repl "await edit('src/a.rb', 'a', 'b')")"
expect_eq "tweak 2: locked: a REPL write( outside the repo passes" allow "$(run_repl "await write('$work_dir/notes/n.md', 'x')")"
expect_eq "tweak 2: locked: a REPL read in the repo passes" allow "$(run_repl "await file('shop.rb').text()")"
expect_eq "tweak 2: locked: a REPL write( in another worktree of the repo passes" allow "$(run_repl "await write('$work_dir/other-wt/shop.rb', 'x')" "$work_dir/other-wt")"
expect_eq "tweak 2: locked: the Write tool in another worktree passes" allow "$(run_write "$work_dir/other-wt/shop.rb")"
expect_eq "tweak 2: locked: a redirect in another worktree passes" allow "$(printf '%s' "$(jq -cn --arg cwd "$work_dir/other-wt" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "Bash", tool_input: {command: "echo x > shop.rb"}}')" | bash "$guard" | grep -q deny && echo deny || echo allow)"
expect_eq "tweak 2: hooks.json runs the guard for the REPL tool" yes "$(jq -r '[.hooks.PreToolUse[] | select(.hooks[].command | contains("guard-review-walk.sh")) | .matcher | contains("REPL")] | any' "$(dirname "$(dirname "$tests_dir")")/kc-reviewer/hooks/hooks.json" | sed 's/true/yes/; s/false/no/')"
# L3: a path with a variable reads as a repo path (it resolves under the session folder), and the denial says so.
# shellcheck disable=SC2016 # the variable is part of the command under test
expect_eq "L3: locked: a write to a variable path is denied" deny "$(run_bash_command 'mkdir -p "$scratch" && cp a.txt "$scratch"/a.txt')"
expect_contains "L3: the denial for a variable path says the guard can't read it" "This path uses a variable the guard can't read. Write the full path and run it again." "$(cat "$work_dir/last-output")"
expect_eq "L3: locked: a literal path in the repo is denied" deny "$(run_bash_command 'echo x > src/lit.rb')"
expect_not_contains "L3: the denial for a literal path has no variable note" "variable the guard can't read" "$(cat "$work_dir/last-output")"
expect_eq "L3: locked: a literal path outside the repo passes" allow "$(run_bash_command "mkdir -p $work_dir/notes/scratch && cp shop.rb $work_dir/notes/scratch/a.rb")"
expect_eq "§G13 the lock script's lift is refused without the token" 1 "$(bash "$lock_script" lift "$round_dir" > /dev/null 2>&1; echo $?)"
expect_eq "§G13 a lift with the token removes the lock" yes "$(KC_REVIEW_LOCK_SKIP=1 bash "$lock_script" lift "$round_dir" > /dev/null; [ -f "$round_dir/review.lock" ] && echo no || echo yes)"
expect_eq "§G13 lifted: an edit in the repo passes again" allow "$(run_write "$repo_dir/shop.rb")"
bash "$lock_script" start "$round_dir" "$repo_dir" > /dev/null
rm -f "$round_dir/review.lock"
for other_folder in "$work_dir/kc-review-abc" "$work_dir/my notes/cart review"; do
  mkdir -p "$other_folder"
  bash "$lock_script" start "$other_folder" "$repo_dir" > /dev/null
  expect_eq "§G13 a round in any other folder holds too: ${other_folder#"$work_dir"/}" deny "$(run_write "$repo_dir/shop.rb")"
  rm -f "$other_folder/review.lock"
  expect_eq "§G13 and lets go once it closed" allow "$(run_write "$repo_dir/shop.rb")"
done

# --- the round hold: review-lock.sh start for round k is refused past the approved plan's count ----------
plan_repo=$work_dir/plan-repo
git init -q -b main "$plan_repo"
run_git_in "$plan_repo" commit -q --allow-empty -m base
run_git_in "$plan_repo" switch -q -c feature
plan_words="yes, one round"
plan_file=$plan_repo/.git/kc-shape/feature.md
mkdir -p "$(dirname "$plan_file")"
printf -- '- [x] §SH17 approval: "%s"\n\n## Plan\n\n- path: src/\n- step review: 1 | reason: small\n- step walk: skip | reason: x\n- step video: skip | reason: x\n- step rework: skip | reason: x\n' "$plan_words" > "$plan_file"
plan_transcript=$work_dir/plan-transcript.jsonl
{ typed_entry "do the task"; typed_entry "$plan_words"; } > "$plan_transcript"
run_round_start() {
  run_payload "$(jq -cn --arg command "bash \"$lock_script\" start $work_dir/kc-pass-z/round-$1 $plan_repo" --arg cwd "$plan_repo" --arg transcript "${2:-$plan_transcript}" '{hook_event_name: "PreToolUse", cwd: $cwd, transcript_path: $transcript, tool_name: "Bash", tool_input: {command: $command}}')"
}
expect_eq "round hold: round 1 of a one-round plan starts" allow "$(run_round_start 1)"
expect_eq "round hold: round 2 of a one-round plan is refused" deny "$(run_round_start 2)"
expect_contains "round hold: the block names the plan's count and the round" "the plan you approved sets 1 review round, and this would start round 2" "$(cat "$work_dir/last-output")"
expect_contains "round hold: the block names the phrase that allows it" 'typing \"approve extra round\"' "$(cat "$work_dir/last-output")"
{ typed_entry "do the task"; typed_entry "$plan_words"; typed_entry "approve extra round"; } > "$work_dir/extra-transcript.jsonl"
expect_eq "round hold: a typed approve extra round lets round 2 start" allow "$(run_round_start 2 "$work_dir/extra-transcript.jsonl")"
expect_eq "round hold: one typed phrase is one extra round" deny "$(run_round_start 3 "$work_dir/extra-transcript.jsonl")"
{ typed_entry "do the task"; assistant_entry "$plan_words"; } > "$work_dir/self-transcript.jsonl"
expect_eq "round hold: a plan the agent approved itself holds every round" deny "$(run_round_start 1 "$work_dir/self-transcript.jsonl")"
sed -i.bak 's/step review: 1/step review: 2/' "$plan_file"
{ typed_entry "do the task"; typed_entry "$plan_words"; typed_entry "$plan_words"; } > "$work_dir/retyped-transcript.jsonl"
expect_eq "round hold: a plan edited after its approval holds every round" deny "$(run_round_start 2)"
expect_eq "round hold: a two-round plan, approved again, lets round 2 start" allow "$(run_round_start 2 "$work_dir/retyped-transcript.jsonl")"
expect_eq "round hold: a two-round plan refuses round 3" deny "$(run_round_start 3 "$work_dir/retyped-transcript.jsonl")"
rm -f "$plan_file" "$plan_file.bak"
expect_eq "round hold: a branch with no plan file is not held here" allow "$(run_round_start 5)"
expect_eq "round hold: a standalone review folder is not a pass round" allow "$(run_payload "$(jq -cn --arg command "bash \"$lock_script\" start $work_dir/kc-review-q $plan_repo" --arg cwd "$plan_repo" '{hook_event_name: "PreToolUse", cwd: $cwd, tool_name: "Bash", tool_input: {command: $command}}')")"

finish

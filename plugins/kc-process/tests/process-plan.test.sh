#!/usr/bin/env bash
# Tests scripts/process-plan.sh: a branch's plan, kept in its shape file, counts only when it lists every step with a
# value and a reason and a path, its approval words are the whole of a message the person typed on the branch (never
# the agent's own words or a relayed message), and the work stays inside its paths. `approved` is the edit guard guard-shape
# reads; `rounds` holds a review round past the plan's count. Each guard's own test file holds the guard's plan cases.
# Real repos in a temp folder.
# The plan is kc-process:do-a-task §DT14.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
require_jq
unset CLAUDE_PLUGIN_ROOT CLAUDE_CONFIG_DIR
export KC_SELF_CORRECT_DIR="$work_dir/self-correct" KC_READY_DIR="$work_dir/ready"
mkdir -p "$KC_SELF_CORRECT_DIR" "$KC_READY_DIR"

repo="$work_dir/repo"
git init -q -b main "$repo"
mkdir -p "$repo/.claude" "$repo/docs" "$repo/src"
printf 'base\n' > "$repo/docs/a.md"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
git init -q --bare "$work_dir/origin.git"
git -C "$repo" remote add origin "$work_dir/origin.git"
git -C "$repo" push -q origin main
run_git_in "$repo" switch -q -c lesson-plan
plan_file=$(bash "$scripts/process-plan.sh" path --dir "$repo")
expect_eq "path: the plan is the branch's shape file, under the git dir" \
  "$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-shape)/lesson-plan.md" "$plan_file"
mkdir -p "$(dirname "$plan_file")"
transcript="$work_dir/transcript.jsonl"
words="yes, one round and no QA"

write_plan() {
  printf '# Shape\n\n- [x] §SH17 approval: "%s"\n\n## Plan\n\n- path: docs/\n- step review: %s | reason: wording only\n- step qa: skip | reason: no screen\n- step video: skip | reason: no screen\n- step rework: do | reason: small\n' "$words" "${1:-1}" > "$plan_file"
}
get_value() { bash "$scripts/process-plan.sh" value "$1" --dir "$repo" --transcript "$transcript"; }
get_approved() { bash "$scripts/process-plan.sh" approved --dir "$repo" --transcript "$transcript" "$@"; }
# write_transcript <message>...: the task first, then each message the person typed.
write_transcript() {
  { typed_entry "fix the docs"; for message in "$@"; do typed_entry "$message"; done; } > "$transcript"
}

write_transcript "$words"
write_plan 1
bash "$scripts/process-plan.sh" check "$plan_file" > /dev/null
record "a complete plan passes check" ok

expect_eq "value: review rounds read from the approved plan" 1 "$(get_value review)"
expect_eq "value: a skipped step reads skip" skip "$(get_value qa)"

printf -- '- [x] §SH17 approval: "%s"\n- path: docs/\n- step review: 3 | reason: x\n- step qa: skip | reason:\n- step ledger: do | reason: removed step\n' "$words" > "$plan_file"
problems=$(bash "$scripts/process-plan.sh" check "$plan_file" || true)
expect_contains "check: a value outside the step's set" "step review: value '3'" "$problems"
expect_contains "check: a step with no reason" "step qa: no reason" "$problems"
expect_contains "check: a missing step" "step video: 0 lines" "$problems"
expect_contains "check: the ledger step is gone" "step ledger: not a plan step" "$problems"
expect_eq "value: an incomplete plan gives nothing" "" "$(get_value qa || true)"

write_plan 1
grep -v 'SH17' "$plan_file" > "$plan_file.tmp" && mv "$plan_file.tmp" "$plan_file"
check_status=0; problems=$(bash "$scripts/process-plan.sh" check "$plan_file") || check_status=$?
expect_eq "check: a plan with no approval line exits 1" 1 "$check_status"
expect_contains "check: a plan with no approval line names it" "no approval line" "$problems"
expect_eq "value: a plan with no approval line gives nothing" "" "$(get_value review || true)"
write_plan 1
grep -v '^- path' "$plan_file" > "$plan_file.tmp" && mv "$plan_file.tmp" "$plan_file"
check_status=0; problems=$(bash "$scripts/process-plan.sh" check "$plan_file") || check_status=$?
expect_eq "check: a plan with no path line exits 1" 1 "$check_status"
expect_contains "check: a plan with no path line names it" "no \"- path:" "$problems"
expect_eq "value: a plan with no path line gives nothing" "" "$(get_value review || true)"

write_plan 1
{ typed_entry "fix the docs"; typed_entry "keep going"; assistant_entry "$words"; } > "$transcript"
expect_eq "§DT14 value: words only Claude wrote do not approve it" "" "$(get_value qa || true)"
{ typed_entry "fix the docs"; typed_entry "keep going"; relayed_entry "$words"; } > "$transcript"
expect_eq "value: words a peer session relayed do not approve it" "" "$(get_value qa || true)"
expect_contains "approved: a relayed approval is named" "not the whole of a message the person typed" "$(get_approved || true)"
{ typed_entry "fix the docs"; typed_entry_at 2000-01-01T00:00:00.000Z "$words"; typed_entry "ok"; } > "$transcript"
expect_eq "value: words typed before the branch existed do not approve it" "" "$(get_value qa || true)"
write_transcript "$words, and then push it"
expect_eq "value: words that are only a piece of a longer message do not approve it" "" "$(get_value qa || true)"
write_transcript "$words"

expect_eq "approved: an approved plan with the work inside its paths passes" 0 "$(get_approved > /dev/null; echo $?)"
expect_eq "approved: a target inside the paths passes" 0 "$(get_approved --target "$repo/docs/new.md" > /dev/null; echo $?)"
approved_output=$(get_approved --target "$repo/src/app.rb" || true)
expect_contains "approved: a target outside the paths is growth" "the plan has grown: src/app.rb" "$approved_output"
printf 'change\n' > "$repo/src/app.rb"
expect_eq "value: a file outside the paths voids the plan (the work grew)" "" "$(get_value qa || true)"
expect_contains "approved: the changed file outside the paths is named" "src/app.rb is outside the approved paths" "$(get_approved || true)"
rm "$repo/src/app.rb"
printf 'more\n' >> "$repo/docs/a.md"
expect_eq "value: a change inside the paths keeps it" skip "$(get_value qa || true)"

expect_contains "approved: no transcript means no approval" "cannot be read" "$(bash "$scripts/process-plan.sh" approved --dir "$repo" || true)"
rm "$plan_file"
expect_contains "approved: no shape file" "no shape file" "$(get_approved || true)"

# The approval stands for the plan the person saw: the first confirmation stamps the plan lines, and a change to
# them afterwards is void until the person types the approval again.
write_transcript "$words"
write_plan 1
get_approved > /dev/null
record "approved: the first confirmation stamps the plan" ok
write_plan 2
expect_contains "approved: plan lines edited after the approval void it" "changed after the person approved them" "$(get_approved || true)"
expect_eq "value: an edited plan gives nothing" "" "$(get_value review || true)"
write_plan 1
expect_eq "approved: putting the approved lines back restores it" "" "$(get_approved || true)"
write_transcript "$words" "$words"
write_plan 2
expect_eq "approved: the person typing the approval again approves the changed plan" "" "$(get_approved || true)"
write_plan 1
write_transcript "$words"
get_approved > /dev/null || true

# A stamp that cannot be written is said, not swallowed: without it a later edit of the approved plan goes unseen.
rm -f "${plan_file%.md}.stamp"
mkdir "${plan_file%.md}.stamp"
expect_contains "approved: an unwritable stamp is reported on stderr" "could not write the approval stamp" "$(get_approved 2>&1 > /dev/null || true)"
rmdir "${plan_file%.md}.stamp"
get_approved > /dev/null || true

# rounds: a review round past the plan's count is refused with the agreed message.
write_plan 1
get_round() { bash "$scripts/process-plan.sh" rounds "$1" --dir "$repo" --transcript "$transcript"; }
expect_eq "rounds: round 1 on a one-round plan passes" 0 "$(get_round 1 > /dev/null; echo $?)"
round_output=$(get_round 2 || true)
expect_contains "rounds: round 2 on a one-round plan is refused, naming the count" "the plan you approved sets 1 review round, and this would start round 2" "$round_output"
expect_contains "rounds: the block names the exact phrase" 'typing "approve extra round"' "$round_output"
expect_contains "rounds: the block says to skip the step otherwise" "skip this step and carry on" "$round_output"
write_transcript "$words" "approve extra round"
expect_eq "rounds: a typed approve extra round lets round 2 through" 0 "$(get_round 2 > /dev/null; echo $?)"
expect_eq "rounds: one phrase covers one extra round, not two" 1 "$(get_round 3 > /dev/null; echo $?)"
write_transcript "$words" "$words"
write_plan 2
expect_eq "rounds: a plan of two rounds lets round 2 through" 0 "$(get_round 2 > /dev/null; echo $?)"
write_transcript "$words" "$words" "$words"
write_plan 0
expect_contains "rounds: a zero-round plan refuses round 1" "sets 0 review rounds, and this would start round 1" "$(get_round 1 || true)"
write_plan 1
{ typed_entry "fix the docs"; assistant_entry "$words"; } > "$transcript"
expect_contains "rounds: an unapproved plan refuses a round" "No approved plan" "$(get_round 1 || true)"
write_transcript "$words"
printf 'change\n' > "$repo/src/app.rb"
expect_contains "rounds: a plan the work outgrew refuses a round" "has grown" "$(get_round 1 || true)"
rm "$repo/src/app.rb"
write_plan 1
# qa: the plan's qa step is "do" (1 QA run) or "skip" (none); a second run on the same content is refused.
set_qa_step() { sed -E "s/^- step (qa|walk): [a-z]*/- step $1: $2/" "$plan_file" > "$plan_file.new" && mv "$plan_file.new" "$plan_file"; rm -f "${plan_file%.md}.stamp"; }
set_qa_step qa "do"
write_transcript "$words"
get_qa() { bash "$scripts/process-plan.sh" qa "$1" --dir "$repo" --transcript "$transcript"; }
expect_eq "qa: run 1 on a plan that does QA passes" 0 "$(get_qa 1 > /dev/null; echo $?)"
qa_output=$(get_qa 2 || true)
expect_contains "qa: run 2 is refused, naming the count" "the plan you approved sets 1 QA run, and this would start QA run 2" "$qa_output"
expect_contains "qa: the block names the exact phrase" 'typing "approve extra QA"' "$qa_output"
write_transcript "$words" "approve extra QA"
expect_eq "qa: a typed approve extra QA lets run 2 through" 0 "$(get_qa 2 > /dev/null; echo $?)"
expect_eq "qa: one phrase covers one extra run, not two" 1 "$(get_qa 3 > /dev/null; echo $?)"
write_transcript "$words" "Approve extra QA."
expect_eq "qa: the phrase in other case with a trailing dot lets run 2 through" 0 "$(get_qa 2 > /dev/null; echo $?)"
write_transcript "$words" "don't approve extra QA yet"
expect_eq "qa: a message that only holds the phrase (a denial) does not let run 2 through" 1 "$(get_qa 2 > /dev/null; echo $?)"
write_transcript "$words" "should I approve extra QA?"
expect_eq "qa: a question that holds the phrase does not let run 2 through" 1 "$(get_qa 2 > /dev/null; echo $?)"
write_transcript "$words" "approve extra walk"
expect_eq "qa: the older phrase approve extra walk still lets run 2 through" 0 "$(get_qa 2 > /dev/null; echo $?)"
expect_eq "qa: the older subcommand walks still counts" 0 "$(bash "$scripts/process-plan.sh" walks 2 --dir "$repo" --transcript "$transcript" > /dev/null; echo $?)"
write_transcript "$words" "approve extra round"
expect_eq "qa: an approve extra round does not allow a QA run" 1 "$(get_qa 2 > /dev/null; echo $?)"
set_qa_step qa skip
write_transcript "$words"
expect_contains "qa: a plan that skips QA refuses run 1" "sets 0 QA runs, and this would start QA run 1" "$(get_qa 1 || true)"
# A shape file written before the rename names the step walk: it still checks, reads and counts as qa.
set_qa_step walk "do"
write_transcript "$words"
bash "$scripts/process-plan.sh" check "$plan_file" > /dev/null
record "an older plan with step walk passes check" ok
expect_eq "value: the step reads as qa from an older plan" "do" "$(get_value qa)"
expect_eq "value: the older name walk is still accepted" "do" "$(get_value walk)"
expect_eq "qa: an older plan's walk step counts as one run" 0 "$(get_qa 1 > /dev/null; echo $?)"
expect_eq "qa: an older plan's walk step refuses run 2" 1 "$(get_qa 2 > /dev/null; echo $?)"
rm "$plan_file"
expect_eq "rounds: a branch with no plan file is not held here" 0 "$(get_round 5 > /dev/null; echo $?)"
expect_eq "qa: a branch with no plan file is not held here" 0 "$(get_qa 5 > /dev/null; echo $?)"

finish

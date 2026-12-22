#!/usr/bin/env bash
# Tests scripts/process-plan.sh: a branch's plan, kept in its shape file, counts only when it lists every step with a
# value and a reason and a path, its approval words are the whole of a message the person typed on the branch (never
# the agent's own words or a relayed message), and the work stays inside its paths. `approved` is the edit guard guard-shape
# reads; Each guard's own test file holds the guard's plan cases.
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
words="yes, one review and no QA"

write_plan() {
  printf '# Shape\n\n- [x] §SH17 approval: "%s"\n\n## Plan\n\n- path: docs/\n- step review: %s | reason: wording only\n- step qa: skip | reason: no screen\n- step video: skip | reason: no screen\n- step rework: do | reason: small\n' "$words" "${1:-1}" > "$plan_file"
}
write_plan
expect_eq "approval-words: the words quoted on the plan's approval line" "$words" "$(bash "$scripts/process-plan.sh" approval-words --dir "$repo")"
rm "$plan_file"
expect_eq "approval-words: nothing, and no failure, with no plan" "" "$(bash "$scripts/process-plan.sh" approval-words --dir "$repo")"
ledger_dir=$(git -C "$repo" rev-parse --absolute-git-dir)/kc-ledger/lesson-plan
mkdir -p "$ledger_dir"
printf 'approved\tapprove the look-back\n' > "$ledger_dir/lookback-feedback.tsv"
expect_eq "approval-words: with no plan, the words that approved the look-back" "approve the look-back" "$(bash "$scripts/process-plan.sh" approval-words --dir "$repo")"
write_plan
expect_eq "approval-words: a plan's words stand alone beside a look-back's" "$words" "$(bash "$scripts/process-plan.sh" approval-words --dir "$repo")"
rm "$plan_file"
printf 'approved\tyes, do it\n' > "$ledger_dir/lookback-feedback.tsv"
expect_eq "approval-words: words that do not name the look-back are none" "" "$(bash "$scripts/process-plan.sh" approval-words --dir "$repo")"
rm -r "$ledger_dir"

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

expect_eq "value: the review step is read from the approved plan" 1 "$(get_value review)"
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

# An older plan sets two rounds: it passes check and reads as the one review.
rm -f "${plan_file%.md}.stamp"
write_plan 2
expect_eq "check: an older review 2 still passes" 0 "$(bash "$scripts/process-plan.sh" check "$plan_file" > /dev/null; echo $?)"
expect_eq "value: and reads as 1" 1 "$(get_value review)"
rm -f "${plan_file%.md}.stamp"

# The approval stands for the plan the person saw: the first confirmation stamps the plan lines, and a change to
# them afterwards is void until the person types the approval again.
write_transcript "$words"
write_plan 1
get_approved > /dev/null
record "approved: the first confirmation stamps the plan" ok
write_plan 0
expect_contains "approved: plan lines edited after the approval void it" "changed after the person approved them" "$(get_approved || true)"
expect_eq "value: an edited plan gives nothing" "" "$(get_value review || true)"
write_plan 1
expect_eq "approved: putting the approved lines back restores it" "" "$(get_approved || true)"
write_transcript "$words" "$words"
write_plan 0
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
expect_eq "qa: another approval does not allow a QA run" 1 "$(get_qa 2 > /dev/null; echo $?)"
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
expect_eq "qa: a branch with no plan file is not held here" 0 "$(get_qa 5 > /dev/null; echo $?)"

# --- follows: one approval covers each branch of a task, in any repo -------------------------------------------
first_repo="$work_dir/first"
git init -q -b main "$first_repo"
run_git_in "$first_repo" commit -q --allow-empty -m base
run_git_in "$first_repo" switch -q -c first-part
first_plan=$(bash "$scripts/process-plan.sh" path --dir "$first_repo")
mkdir -p "$(dirname "$first_plan")"
run_git_in "$repo" switch -q -c second-part
second_plan=$(bash "$scripts/process-plan.sh" path --dir "$repo")
# write_task_plan <file> [<line>]: a complete plan for docs/, with <line> (the follows line) added.
write_task_plan() {
  printf '# Shape\n\n- [x] §SH17 approval: "%s"\n%s\n\n## Plan\n\n- path: docs/\n- step review: 1 | reason: small\n- step qa: skip | reason: no screen\n- step video: skip | reason: no screen\n' "$words" "${2:-}" > "$1"
}
# The approval was typed before the second branch existed, and is not the latest message.
write_followed_transcript() {
  { typed_entry "do the task"; typed_entry_at 2000-01-01T00:00:00.000Z "${1:-$words}"; typed_entry "now the second part"; } > "$transcript"
}
get_follow_problem() { get_approved || true; }
reset_follow() {
  rm -f "${first_plan%.md}.stamp" "${second_plan%.md}.stamp"
  write_task_plan "$first_plan"
  { typed_entry "do the task"; typed_entry "$words"; } > "$transcript"
  bash "$scripts/process-plan.sh" approved --dir "$first_repo" --transcript "$transcript" > /dev/null
  write_task_plan "$second_plan" "- follows: $first_plan"
  write_followed_transcript
}

reset_follow
expect_eq "follows: an approval typed before this branch stands" "" "$(get_follow_problem)"
expect_eq "follows: the steps are read from this branch's plan" 1 "$(get_value review)"
write_task_plan "$second_plan"
expect_contains "follows: without the line the same words do not stand" "typed on this branch" "$(get_follow_problem)"

reset_follow
sed '/^- step qa/d' "$first_plan" > "$first_plan.new" && mv "$first_plan.new" "$first_plan"
expect_contains "follows: the followed plan must pass check" "does not pass check" "$(get_follow_problem)"

reset_follow
rm "${first_plan%.md}.stamp"
expect_contains "follows: the followed plan must be stamped" "was never approved as it stands" "$(get_follow_problem)"

reset_follow
sed 's/^- path: docs\//- path: src\//' "$first_plan" > "$first_plan.new" && mv "$first_plan.new" "$first_plan"
expect_contains "follows: the followed plan's lines must match its stamp" "was never approved as it stands" "$(get_follow_problem)"

reset_follow
words="yes, something else" write_task_plan "$second_plan" "- follows: $first_plan"
write_followed_transcript "yes, something else"
expect_contains "follows: both plans quote the same words" "quotes other approval words" "$(get_follow_problem)"

reset_follow
write_followed_transcript "something never approved"
expect_contains "follows: the words must be a message typed in this session" "not the whole of a message the person typed" "$(get_follow_problem)"

reset_follow
third_plan="$work_dir/third.md"
write_task_plan "$third_plan" "- follows: $first_plan"
cp "${first_plan%.md}.stamp" "${third_plan%.md}.stamp"
write_task_plan "$second_plan" "- follows: $third_plan"
expect_contains "follows: a follow of a follow is refused" "name the first plan" "$(get_follow_problem)"

reset_follow
reset_follow
sed -i.bak 's/step review: 1/step review: 0/' "$second_plan"
expect_contains "follows: a follower cannot drop the followed plan's review" "copy the followed value" "$(get_follow_problem)"
reset_follow
sed -i.bak 's/step qa: skip/step qa: do/' "$first_plan"
rm -f "${first_plan%.md}.stamp"
{ typed_entry "do the task"; typed_entry "$words"; } > "$transcript"
bash "$scripts/process-plan.sh" approved --dir "$first_repo" --transcript "$transcript" > /dev/null
write_followed_transcript
expect_contains "follows: nor skip the QA it sets" "copy the followed value" "$(get_follow_problem)"
sed -i.bak 's/step qa: skip/step qa: do/' "$second_plan"
rm -f "${second_plan%.md}.stamp"
expect_eq "follows: the same steps stand" "" "$(get_follow_problem)"
write_task_plan "$second_plan" "- follows: ../first.md"
expect_contains "follows: a relative path is refused" "absolute path" "$(get_follow_problem)"

reset_follow
get_approved > /dev/null
sed 's/^- path: docs\//- path: src\//' "$second_plan" > "$second_plan.new" && mv "$second_plan.new" "$second_plan"
expect_contains "follows: this branch's plan is stamped, so a later edit voids it" "changed after the person approved them" "$(get_follow_problem)"

reset_follow
printf 'change\n' > "$repo/src/app.rb"
expect_contains "follows: a file outside this plan's paths voids it" "outside the approved paths" "$(get_follow_problem)"
rm "$repo/src/app.rb"

finish

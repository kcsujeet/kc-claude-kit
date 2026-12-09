#!/usr/bin/env bash
# Tests scripts/process-plan.sh: a branch's plan counts only when it lists every step with a value and
# a reason, its approved words are the whole of a message the person typed on the branch, and the work
# stays inside its scope. Each guard's own test file holds the guard's plan cases. Real repos in a temp
# folder.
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
printf -- '---\nledger: true\n---\n\n# Checklist\n' > "$repo/.claude/hand-off-checklist.md"
printf 'base\n' > "$repo/docs/a.md"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
git init -q --bare "$work_dir/origin.git"
git -C "$repo" remote add origin "$work_dir/origin.git"
git -C "$repo" push -q origin main
run_git_in "$repo" switch -q -c lesson-plan
plan_file=$(bash "$scripts/process-plan.sh" path --dir "$repo")
expect_eq "path: the plan file sits under the git dir, named for the branch" \
  "$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-plan)/lesson-plan.tsv" "$plan_file"
mkdir -p "$(dirname "$plan_file")"
transcript="$work_dir/transcript.jsonl"
words="yes, one round and no walk"

write_plan() {
  printf 'approved\t%s\nscope\tdocs/\nreview\t%s\twording only\nwalk\tskip\tno screen\nvideo\tskip\tno screen\nledger\tskip\tno lesson\nrework\tdo\tsmall\n' "$words" "${1:-1}" > "$plan_file"
}
get_value() { bash "$scripts/process-plan.sh" value "$1" --dir "$repo" --transcript "$transcript"; }
# write_transcript <message>...: the task first, then each message the person typed.
write_transcript() {
  { typed_entry "fix the docs"; for message in "$@"; do typed_entry "$message"; done; } > "$transcript"
}

write_transcript "$words"
write_plan 1
bash "$scripts/process-plan.sh" check "$plan_file" > /dev/null
record "a complete plan passes check" ok

expect_eq "value: review rounds read from the approved plan" 1 "$(get_value review)"
expect_eq "value: a skipped step reads skip" skip "$(get_value walk)"

printf 'approved\t%s\nscope\tdocs/\nreview\t3\tx\nwalk\tskip\t\n' "$words" > "$plan_file"
problems=$(bash "$scripts/process-plan.sh" check "$plan_file" || true)
expect_contains "check: a value outside the step's set" "step review: value '3'" "$problems"
expect_contains "check: a step with no reason" "step walk: no reason" "$problems"
expect_contains "check: a missing step" "step ledger: 0 lines" "$problems"
expect_eq "value: an incomplete plan gives nothing" "" "$(get_value walk || true)"

write_plan 1
grep -v '^approved' "$plan_file" > "$plan_file.tmp" && mv "$plan_file.tmp" "$plan_file"
check_status=0; problems=$(bash "$scripts/process-plan.sh" check "$plan_file") || check_status=$?
expect_eq "check: a plan with no approved line exits 1" 1 "$check_status"
expect_contains "check: a plan with no approved line names it" "no approved" "$problems"
expect_eq "value: a plan with no approved line gives nothing" "" "$(get_value review || true)"
write_plan 1
grep -v '^scope' "$plan_file" > "$plan_file.tmp" && mv "$plan_file.tmp" "$plan_file"
check_status=0; problems=$(bash "$scripts/process-plan.sh" check "$plan_file") || check_status=$?
expect_eq "check: a plan with no scope line exits 1" 1 "$check_status"
expect_contains "check: a plan with no scope line names it" "no scope" "$problems"
expect_eq "value: a plan with no scope line gives nothing" "" "$(get_value review || true)"

write_plan 1
{ typed_entry "fix the docs"; typed_entry "keep going"; assistant_entry "$words"; } > "$transcript"
expect_eq "value: words only Claude wrote do not approve it" "" "$(get_value walk || true)"
{ typed_entry "fix the docs"; typed_entry_at 2000-01-01T00:00:00.000Z "$words"; typed_entry "ok"; } > "$transcript"
expect_eq "value: words typed before the branch existed do not approve it" "" "$(get_value walk || true)"
write_transcript "$words, and then push it"
expect_eq "value: words that are only a piece of a longer message do not approve it" "" "$(get_value walk || true)"
write_transcript "$words"

printf 'change\n' > "$repo/src/app.rb"
expect_eq "value: a file outside the scope voids the plan (the work grew)" "" "$(get_value walk || true)"
rm "$repo/src/app.rb"
printf 'more\n' >> "$repo/docs/a.md"
expect_eq "value: a change inside the scope keeps it" skip "$(get_value walk || true)"

finish

#!/usr/bin/env bash
# Tests scripts/qa-flag.sh (code-review §G8): the QA walk flag moves only on proof. On: a clean self-correct
# record (own change), a finished review report (a teammate's PR) or the person's typed "allow QA walk" (once per
# use). Off: the walk's receipt or the person's typed "stop QA walk". One walk per content when the approved plan
# says so, with "approve extra walk" for another. Real repos in a temp folder.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
scripts_dir="$(dirname "$tests_dir")/scripts"
scripts="$(dirname "$(dirname "$tests_dir")")/kc-process/scripts"
# shellcheck source=../../kc-process/tests/lib/process-plan.sh
. "$(dirname "$(dirname "$tests_dir")")/kc-process/tests/lib/process-plan.sh"
flag=$scripts_dir/qa-flag.sh
require_jq

export KC_QA_DIR=$work_dir/qa KC_SELF_CORRECT_DIR=$work_dir/records
mkdir -p "$KC_SELF_CORRECT_DIR"
repo=$work_dir/repo
git init -q -b main "$repo"
printf 'total = 1\n' > "$repo/shop.rb"
run_git_in "$repo" add shop.rb
run_git_in "$repo" commit -q -m base
run_git_in "$repo" switch -q -c feature
tree=$(cd "$repo" && bash "$scripts_dir/tree-hash.sh")
transcript=$work_dir/transcript.jsonl

run_flag() { bash "$flag" "$@" --dir "$repo"; }
# Prints the command's exit code; its output is kept in last-output.
get_exit_code() { local code=0; "$@" > "$work_dir/last-output" 2>&1 || code=$?; echo "$code"; }
get_state() { bash "$flag" status --dir "$repo" || true; }
write_record() { printf 'tree=%s\nclean=%s\n' "$tree" "$1" > "$KC_SELF_CORRECT_DIR/$tree"; }

expect_eq "a checkout with no flag is off" off "$(get_state)"

# --- your own change: a clean self-correct record ----------------------------------------------------------
expect_eq "on --own with no record is refused" 1 "$(get_exit_code run_flag on --own)"
expect_contains "the refusal says the record is missing" "no clean kc-process:self-correct record" "$(cat "$work_dir/last-output")"
expect_eq "refused: still off" off "$(get_state)"
expect_not_contains "with no record it lists no findings" "Not settled yet" "$(cat "$work_dir/last-output")"
write_record no
printf 'unsettled=shop.rb:1 the closed-shop message\nunsettled=shop.rb:9 an old slow loop\n' >> "$KC_SELF_CORRECT_DIR/$tree"
expect_eq "on --own with an open record is refused" 1 "$(get_exit_code run_flag on --own)"
expect_contains "§SC3 the refusal names each unsettled finding" $'Not settled yet:\n  shop.rb:1 the closed-shop message\n  shop.rb:9 an old slow loop' "$(cat "$work_dir/last-output")"
expect_contains "§SC3 it says to settle them" "fix it, drop it with its reason, or move it to a named ticket or pull request" "$(cat "$work_dir/last-output")"
expect_contains "§SC3 it never sends the agent to ask for the walk" "never to allow the walk" "$(cat "$work_dir/last-output")"
write_record yes
expect_eq "on --own with a clean record turns it on" 0 "$(get_exit_code run_flag on --own)"
expect_eq "on, by own" "on own" "$(get_state)"
expect_eq "off --walked turns it off" 0 "$(get_exit_code run_flag off --walked)"
expect_eq "off after the walk" off "$(get_state)"
printf 'total = 2\n' > "$repo/shop.rb"
expect_eq "on --own after the content changed is refused" 1 "$(get_exit_code run_flag on --own)"
printf 'total = 1\n' > "$repo/shop.rb"

# --- a teammate's PR: the finished report --------------------------------------------------------------------
write_good_report "$work_dir/good-report.md"
printf '%s\n' '**Topic status:**' > "$work_dir/bad-report.md"
expect_eq "on --report with a report that fails its check is refused" 1 "$(get_exit_code run_flag on --report "$work_dir/bad-report.md")"
expect_eq "on --report with a file that is not there is refused" 1 "$(get_exit_code run_flag on --report "$work_dir/none.md")"
expect_eq "off while refused" off "$(get_state)"
expect_eq "on --report with a finished report turns it on" 0 "$(get_exit_code run_flag on --report "$work_dir/good-report.md")"
expect_eq "on, by report" "on report" "$(get_state)"
run_flag off --walked > /dev/null

# --- the person's words: once per use -------------------------------------------------------------------------
{ typed_entry "go ahead"; } > "$transcript"
expect_eq "on --person without the typed words is refused" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
expect_contains "§SC3 it does not send the agent to ask for the words" "never ask for them" "$(cat "$work_dir/last-output")"
{ typed_entry "go ahead"; assistant_entry "allow QA walk"; } > "$transcript"
expect_eq "on --person with the words only in the agent's own text is refused" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "ok, allow QA walk"; } > "$transcript"
expect_eq "on --person with the typed words turns it on" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
expect_eq "on, by person" "on person" "$(get_state)"
run_flag off --walked > /dev/null
expect_eq "the same typed words are not used twice" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "ok, allow QA walk"; typed_entry "and again: allow QA walk"; } > "$transcript"
expect_eq "a second typed phrase allows a second use" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
expect_eq "off --person without the typed words is refused" 1 "$(get_exit_code run_flag off --person --transcript "$transcript")"
expect_contains "it says the walk stays on, not to settle a review" "never ask for them. The walk stays on until it ends" "$(cat "$work_dir/last-output")"
expect_eq "still on" "on person" "$(get_state)"
{ typed_entry "go ahead"; typed_entry "stop QA walk"; } > "$transcript"
expect_eq "off --person with the typed words turns it off" 0 "$(get_exit_code run_flag off --person --transcript "$transcript")"
expect_eq "off by the person" off "$(get_state)"
expect_eq "no mode is a usage error" 2 "$(get_exit_code run_flag on)"

# --- one walk per content when the plan says so ---------------------------------------------------------------
# A fresh state folder: no walk of this content has finished yet.
export KC_QA_DIR=$work_dir/qa-plan
plan_repo=$repo
write_approved_plan "$plan_repo" "$transcript" src/ walk "do"
write_record yes
expect_eq "plan: the first walk of the content is allowed" 0 "$(get_exit_code run_flag on --own --transcript "$transcript")"
run_flag off --walked > /dev/null
expect_eq "plan: a second walk of the same content is refused" 1 "$(get_exit_code run_flag on --own --transcript "$transcript")"
expect_contains "plan: the block names the plan's count and the walk" "the plan you approved sets 1 QA walk, and this would start walk 2" "$(cat "$work_dir/last-output")"
expect_contains "plan: the block names the phrase that allows it" 'typing "approve extra walk"' "$(cat "$work_dir/last-output")"
{ typed_entry "do the task"; typed_entry "yes, that plan"; typed_entry "approve extra walk"; } > "$transcript"
expect_eq "plan: a typed approve extra walk allows the second walk" 0 "$(get_exit_code run_flag on --own --transcript "$transcript")"
run_flag off --walked > /dev/null
expect_eq "plan: one typed phrase is one extra walk" 1 "$(get_exit_code run_flag on --own --transcript "$transcript")"
{ typed_entry "do the task"; typed_entry "yes, that plan"; typed_entry "allow QA walk"; typed_entry "allow QA walk"; } > "$transcript"
expect_eq "plan: the person's own allow is not held by the count" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
run_flag off --walked > /dev/null
export KC_QA_DIR=$work_dir/qa-skip
write_approved_plan "$plan_repo" "$transcript" src/ walk skip
expect_eq "plan: a plan that skips the walk refuses the first one" 1 "$(get_exit_code run_flag on --own --transcript "$transcript")"
expect_contains "plan: the block says the plan sets 0 walks" "sets 0 QA walks, and this would start walk 1" "$(cat "$work_dir/last-output")"
rm -f "$(bash "$scripts/process-plan.sh" path --dir "$plan_repo")"
expect_eq "a branch with no plan file: walks are not counted" 0 "$(get_exit_code run_flag on --own --transcript "$transcript")"

finish

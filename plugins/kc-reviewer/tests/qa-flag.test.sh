#!/usr/bin/env bash
# Tests scripts/qa-flag.sh (code-review §G8): the QA flag moves only on proof. On: a clean self-correct
# record (own change), a finished review report (a teammate's PR) or the person's typed "allow QA" (once per
# use). Off: the QA run's receipt or the person's typed "stop QA". One QA run per content when the approved plan
# says so, with "approve extra QA" for another. Real repos in a temp folder.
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
expect_contains "§SC3 it never sends the agent to ask for QA" "never to allow QA" "$(cat "$work_dir/last-output")"
write_record yes
expect_eq "on --own with a clean record turns it on" 0 "$(get_exit_code run_flag on --own)"
expect_eq "on, by own" "on own" "$(get_state)"
expect_eq "off --done turns it off" 0 "$(get_exit_code run_flag off --done)"
expect_eq "off after the QA run" off "$(get_state)"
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
run_flag off --done > /dev/null

# --- the person's words: once per use -------------------------------------------------------------------------
{ typed_entry "go ahead"; } > "$transcript"
expect_eq "on --person without the typed words is refused" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
expect_contains "§SC3 it does not send the agent to ask for the words" "never ask for them" "$(cat "$work_dir/last-output")"
{ typed_entry "go ahead"; assistant_entry "allow QA"; } > "$transcript"
expect_eq "on --person with the words only in the agent's own text is refused" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "Allow QA."; } > "$transcript"
expect_eq "on --person with the typed words turns it on" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
expect_eq "on, by person" "on person" "$(get_state)"
run_flag off --done > /dev/null
expect_eq "the same typed words are not used twice" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "allow QA"; typed_entry "allow QA"; } > "$transcript"
expect_eq "a second typed phrase allows a second use" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
expect_eq "off --person without the typed words is refused" 1 "$(get_exit_code run_flag off --person --transcript "$transcript")"
expect_contains "it says QA stays on, not to settle a review" "never ask for them. QA stays on until it ends" "$(cat "$work_dir/last-output")"
expect_eq "still on" "on person" "$(get_state)"
{ typed_entry "go ahead"; typed_entry "stop QA"; } > "$transcript"
expect_eq "off --person with the typed words turns it off" 0 "$(get_exit_code run_flag off --person --transcript "$transcript")"
expect_eq "off by the person" off "$(get_state)"
expect_eq "no mode is a usage error" 2 "$(get_exit_code run_flag on)"

# --- the older words: "allow QA walk" and "stop QA walk" still work; any other phrase is refused ------------------------
export KC_QA_DIR=$work_dir/qa-old-phrases
{ typed_entry "go ahead"; typed_entry "allow the QA"; } > "$transcript"
expect_eq "a different phrase (allow the QA) does not allow QA" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "let QA run"; } > "$transcript"
expect_eq "another different phrase does not allow QA" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "allow QA walk"; } > "$transcript"
expect_eq "the older allow QA walk allows QA" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
expect_eq "off --done turns it off" 0 "$(get_exit_code run_flag off --done)"
expect_eq "the older words are used up like the new ones" 1 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "allow QA walk"; typed_entry "allow QA"; } > "$transcript"
expect_eq "allow QA allows QA, after the older words were used once" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
{ typed_entry "go ahead"; typed_entry "stop QA walk"; } > "$transcript"
expect_eq "the older stop QA walk turns it off" 0 "$(get_exit_code run_flag off --person --transcript "$transcript")"
expect_eq "off after the older stop words" off "$(get_state)"

# --- typed words are the whole message, not a part of one ---------------------------------------------------------
# get_person_exit <on|off> <message>: the exit code of the flag with that one typed message; each case has its own state folder.
get_person_exit() {
  KC_QA_DIR=$(mktemp -d "$work_dir/qa-whole.XXXXXX")
  export KC_QA_DIR
  { typed_entry "go ahead"; typed_entry "$2"; } > "$transcript"
  get_exit_code run_flag "$1" --person --transcript "$transcript"
}
expect_eq "whole message: allow QA allows QA" 0 "$(get_person_exit on "allow QA")"
expect_eq "whole message: Allow QA. (case, trailing dot) allows QA" 0 "$(get_person_exit on "Allow QA.")"
expect_eq "whole message: spaces, case and a trailing bang allow QA" 0 "$(get_person_exit on "  allow qa!  ")"
expect_eq "whole message: the older allow QA walk allows QA" 0 "$(get_person_exit on "allow QA walk")"
expect_eq "whole message: don't allow QA yet does not allow QA" 1 "$(get_person_exit on "don't allow QA yet")"
expect_eq "whole message: should I allow QA? does not allow QA" 1 "$(get_person_exit on "should I allow QA?")"
expect_eq "whole message: stop QA turns it off" 0 "$(get_person_exit off "stop QA")"
expect_eq "whole message: the older stop QA walk turns it off" 0 "$(get_person_exit off "stop QA walk")"
expect_eq "whole message: don't stop QA yet does not turn it off" 1 "$(get_person_exit off "don't stop QA yet")"
expect_eq "whole message: should I stop QA? does not turn it off" 1 "$(get_person_exit off "should I stop QA?")"

# --- one QA run per content when the plan says so ---------------------------------------------------------------
# A fresh state folder: no test of this content has finished yet.
export KC_QA_DIR=$work_dir/qa-plan
plan_repo=$repo
write_approved_plan "$plan_repo" "$transcript" src/ qa "do"
write_record yes
expect_eq "plan: the first QA run of the content is allowed" 0 "$(get_exit_code run_flag on --own --transcript "$transcript")"
run_flag off --done > /dev/null
expect_eq "plan: a second QA run of the same content is refused" 1 "$(get_exit_code run_flag on --own --transcript "$transcript")"
expect_contains "plan: the block names the plan's count and the run" "the plan you approved sets 1 QA run, and this would start QA run 2" "$(cat "$work_dir/last-output")"
expect_contains "plan: the block names the phrase that allows it" 'typing "approve extra QA"' "$(cat "$work_dir/last-output")"
{ typed_entry "do the task"; typed_entry "yes, that plan"; typed_entry "approve extra QA"; } > "$transcript"
expect_eq "plan: a typed approve extra QA allows the second QA run" 0 "$(get_exit_code run_flag on --own --transcript "$transcript")"
run_flag off --done > /dev/null
expect_eq "plan: one typed phrase is one extra QA run" 1 "$(get_exit_code run_flag on --own --transcript "$transcript")"
{ typed_entry "do the task"; typed_entry "yes, that plan"; typed_entry "allow QA"; typed_entry "allow QA"; } > "$transcript"
expect_eq "plan: the person's own allow is not held by the count" 0 "$(get_exit_code run_flag on --person --transcript "$transcript")"
run_flag off --done > /dev/null
export KC_QA_DIR=$work_dir/qa-skip
write_approved_plan "$plan_repo" "$transcript" src/ qa skip
expect_eq "plan: a plan that skips QA refuses the first one" 1 "$(get_exit_code run_flag on --own --transcript "$transcript")"
expect_contains "plan: the block says the plan sets 0 QA runs" "sets 0 QA runs, and this would start QA run 1" "$(cat "$work_dir/last-output")"
rm -f "$(bash "$scripts/process-plan.sh" path --dir "$plan_repo")"
expect_eq "a branch with no plan file: QA runs are not counted" 0 "$(get_exit_code run_flag on --own --transcript "$transcript")"

# --- a count written under the older file name (walks-<key>.txt) still holds ---------------------------------------------
export KC_QA_DIR=$work_dir/qa-name-seed
write_approved_plan "$repo" "$transcript" src/ qa "do"
write_record yes
run_flag on --own --transcript "$transcript" > /dev/null
run_flag off --done > /dev/null
runs_name=$(basename "$(ls "$KC_QA_DIR"/walks-*.txt)")
export KC_QA_DIR=$work_dir/qa-name-older
mkdir -p "$KC_QA_DIR"
printf '%s\n' "$tree" > "$KC_QA_DIR/$runs_name"
expect_eq "run count: a tree written under walks-<key>.txt counts as a finished run" 1 "$(get_exit_code run_flag on --own --transcript "$transcript")"

# --- an older kc-process (a separate install) rejects the qa subcommand: the flag asks with walks ------------------
old_plugins=$work_dir/old-plugins
mkdir "$old_plugins"
cp -R "$(dirname "$scripts_dir")" "$(dirname "$scripts")" "$(dirname "$(dirname "$tests_dir")")/kc-handbook" "$old_plugins/"
mv "$old_plugins/kc-process/scripts/process-plan.sh" "$old_plugins/kc-process/scripts/process-plan-current.sh"
# shellcheck disable=SC2016 # the stub script's own $1 and $@ are written out unexpanded
printf '#!/usr/bin/env bash\n[ "$1" != qa ] || { echo "usage: process-plan.sh walks" >&2; exit 2; }\nexec bash "$(dirname "$0")/process-plan-current.sh" "$@"\n' > "$old_plugins/kc-process/scripts/process-plan.sh"
export KC_QA_DIR=$work_dir/qa-old-process
write_record yes
write_approved_plan "$repo" "$transcript" src/ qa "do"
run_flag_with_old_process() { bash "$old_plugins/kc-reviewer/scripts/qa-flag.sh" "$@" --dir "$repo"; }
expect_eq "old kc-process: the first QA run is allowed, asked with walks" 0 "$(get_exit_code run_flag_with_old_process on --own --transcript "$transcript")"
run_flag_with_old_process off --done > /dev/null
expect_eq "old kc-process: a second QA run is still refused by the plan's count" 1 "$(get_exit_code run_flag_with_old_process on --own --transcript "$transcript")"
expect_contains "old kc-process: the refusal is the plan's block, not a usage error" "the plan you approved sets 1 QA run" "$(cat "$work_dir/last-output")"

# --- a kc-process too old to read a whole typed message: the flag refuses and says so ------------------------------------
perl -pi -e 's/count_whole_typed_messages/count_whole_typed_messages_gone/g' "$old_plugins/kc-process/scripts/lib/hook-input.sh"
export KC_QA_DIR=$work_dir/qa-too-old
{ typed_entry "go ahead"; typed_entry "allow QA"; } > "$transcript"
expect_eq "too-old kc-process: allow QA is refused" 1 "$(get_exit_code run_flag_with_old_process on --person --transcript "$transcript")"
expect_contains "too-old kc-process: the refusal says to update it" "too old to read a whole typed message" "$(cat "$work_dir/last-output")"

finish


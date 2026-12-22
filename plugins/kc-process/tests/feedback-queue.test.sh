#!/usr/bin/env bash
# Tests scripts/feedback-queue.sh: every message, comment and QA row waits in the queue until it has a verdict, and a
# pull request, a merge and a ticket move wait for the queue; a plain push does not.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
require_jq
scripts="$(dirname "$tests_dir")/scripts"
export KC_QUEUE_DIR="$work_dir/queue"
repo="$work_dir/repo"
git init -q -b sale-badge "$repo"
run_git_in "$repo" commit -q --allow-empty -m base
transcript="$work_dir/session-1.jsonl"
plan=$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-shape/sale-badge.md)
mkdir -p "$(dirname "$plan")"
echo '- [x] §SH17 approval: "yes, build it"' > "$plan"

queue() { local action=$1; shift; bash "$scripts/feedback-queue.sh" "$action" "$@" --transcript "$transcript" --dir "$repo" 2>&1; }
status_of() { "$@" > /dev/null 2>&1 && echo 0 || echo $?; }
get_id() { queue list | awk -F '\t' -v text="$1" '$3 == text { print $1 }'; }
settle() { printf '%s\t%s\t%s\n' "$@" | queue settle; }

{ typed_entry "add a sale badge"; typed_entry "yes, build it"; typed_entry "Tool loaded."; } > "$transcript"
expect_eq "the task, the plan's approval and the app's own lines are no items" "" "$(queue list)"
expect_eq "an empty queue passes" 0 "$(status_of queue check)"
expect_not_contains "the app's own line is not on the feedback list either" "Tool loaded" "$(bash "$scripts/feedback-ledger.sh" list "$transcript")"

# What was said before the plan's yes shaped the plan; a yes repeated later is an item.
{ typed_entry "add a sale badge"; typed_entry "should it be red?"; typed_entry "yes, build it"; typed_entry "yes, build it"; } > "$work_dir/session-0.jsonl"
expect_eq "only what comes after the plan's first yes is an item" "typed	yes, build it" "$(bash "$scripts/feedback-queue.sh" list --transcript "$work_dir/session-0.jsonl" --dir "$repo" | cut -f2,3)"
{ typed_entry "Tool loaded."; typed_entry "[Cross-session delivery notice] delivered"; typed_entry "[SYSTEM NOTIFICATION - NOT USER INPUT]"; } >> "$transcript"
expect_eq "a machine's notice is no item" "" "$(queue list)"

typed_entry "make the badge green" >> "$transcript"
first_id=$(get_id "make the badge green")
expect_eq "a typed message is one item" "typed	make the badge green" "$(queue list | cut -f2,3)"
typed_entry "make the badge green" >> "$transcript"
expect_eq "the same words twice are two items" 2 "$(queue list | cut -f1 | sort -u | grep -c .)"
expect_eq "an item keeps its id as the transcript grows" "$first_id" "$(queue list | head -n 1 | cut -f1)"

comment="too small on a phone https://example.test/shop/pull/7#r1"
queue add review "$comment" > /dev/null
queue add review "$comment" > /dev/null
expect_eq "an item from outside is added once" 1 "$(queue list | grep -c 'too small')"

output=$(queue check) && failed=no || failed=yes
expect_eq "unsettled items fail the check" yes "$failed"
expect_contains "it lists them" "too small on a phone" "$output"
expect_contains "it gives the one command that answers them all" "feedback-queue.sh settle" "$output"

second_id=$(queue list | sed -n 2p | cut -f1)
comment_id=$(get_id "$comment")
output=$(settle "$first_id" 'done' abc1234 "$second_id" answered "") && refused=no || refused=yes
expect_eq "an empty reason refuses the call" yes "$refused"
output=$(settle "$first_id" 'done' abc1234 nope-1 left "not ours") && refused=no || refused=yes
expect_eq "an unknown id refuses the call" yes "$refused"
output=$(settle "$first_id" fixed abc1234) && refused=no || refused=yes
expect_eq "an unknown verdict refuses the call" yes "$refused"
expect_eq "a refused call writes nothing" 3 "$(queue list | grep -c .)"
settle "$first_id" 'done' abc1234 "$second_id" not-feedback "said twice" "$comment_id" left "the design says so" > /dev/null
expect_eq "a settled queue lists nothing" "" "$(queue list)"
expect_eq "and passes" 0 "$(status_of queue check)"

expect_not_contains "the ledger's list reads the transcript only" "$comment" "$(bash "$scripts/feedback-ledger.sh" list "$transcript")"
listed=$(bash "$scripts/feedback-ledger.sh" list "$transcript" | queue annotate)
expect_contains "the look-back's list shows each verdict beside its item" "make the badge green	done: abc1234" "$listed"
expect_contains "and the items added from outside" "review	$comment	left: the design says so" "$listed"

expect_eq "two sessions never share a file" 1 "$(find "$KC_QUEUE_DIR" -type f -name 'session-1*' | grep -c .)"
touch -t 202001010000 "$KC_QUEUE_DIR/old-session"
queue add qa "row 3: price is cut off" > /dev/null
expect_eq "a queue older than 60 days is removed" no "$([ -e "$KC_QUEUE_DIR/old-session" ] && echo yes || echo no)"
expect_eq "a transcript that cannot be read is not a queue failure" 2 "$(status_of bash "$scripts/feedback-queue.sh" check --transcript "$work_dir/none.jsonl")"

# --- where it holds ---------------------------------------------------------------------------------
export KC_READY_DIR="$work_dir/receipts" KC_SELF_CORRECT_DIR="$work_dir/records"
payload() { jq -nc --arg command "$1" --arg cwd "$repo" --arg transcript "$transcript" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, transcript_path: $transcript, tool_input: {command: $command}}'; }
ask_guard() { payload "$2" | bash "$scripts/$1"; }
expect_contains "a pull request waits for the queue" "row 3: price is cut off" "$(ask_guard guard-hand-off.sh 'gh pr create --title t --body b')"
expect_contains "a merge waits for the queue" "row 3: price is cut off" "$(ask_guard guard-merge.sh 'gh pr merge 7')"
reason=$(ask_guard guard-merge.sh 'gh pr merge 7' | jq -r '.hookSpecificOutput.permissionDecisionReason')
expect_eq "each queued item is on a line of its own" 1 "$(grep -Ec '^  [0-9a-f]+-1  qa  row 3: price is cut off$' <<< "$reason")"
# shellcheck disable=SC2016 # the inner shell expands its own arguments
expect_eq "a deny keeps a reason's line breaks" $'one "a"\ntwo' "$(bash -c '. "$1"; print_pretooluse_deny "$2"' _ "$scripts/lib/hook-input.sh" $'one "a"\ntwo' | jq -r '.hookSpecificOutput.permissionDecisionReason')"
expect_contains "a deny survives a broken character under a UTF-8 locale" "bad" "$(LC_ALL=en_US.UTF-8 bash -c '. "$1"; print_pretooluse_deny "$2"' _ "$scripts/lib/hook-input.sh" $'bad \xc3' 2> /dev/null)"
expect_not_contains "a plain push does not" "row 3" "$(ask_guard guard-hand-off.sh 'git push')"
move=$(jq -nc --arg cwd "$repo" --arg transcript "$transcript" '{tool_name: "mcp__tracker__transitionIssue", cwd: $cwd, transcript_path: $transcript, tool_input: {transitionName: "In Review"}}')
expect_contains "a ticket move waits for the queue" "row 3: price is cut off" "$(bash "$scripts/guard-tracker-transition.sh" <<< "$move" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
progress=$(jq -nc --arg cwd "$repo" --arg transcript "$transcript" '{tool_name: "mcp__tracker__transitionIssue", cwd: $cwd, transcript_path: $transcript, tool_input: {transitionName: "In Progress"}}')
expect_eq "a move to another state is not held by a waiting item" "" "$(bash "$scripts/guard-tracker-transition.sh" <<< "$progress")"
settle "$(get_id "row 3: price is cut off")" 'done' cart.css > /dev/null
expect_not_contains "with the queue answered the merge is not held by it" "queued" "$(ask_guard guard-merge.sh 'gh pr merge 7')"

# --- the yes to a merge does not hold that merge ------------------------------------------------------
# hold_after <message>...: whether the merge guard names the queue after these, the only items.
hold_after() {
  local message ask
  { typed_entry "add a sale badge"; typed_entry "yes, build it"; for message in "$@"; do typed_entry "$message"; done; } > "$transcript"
  rm -rf "$KC_QUEUE_DIR"
  ask=$(ask_guard guard-merge.sh 'gh pr merge 7')
  case "$ask" in *queued*) echo held ;; *) echo passes ;; esac
}
for yes in "approve merge" "yes" "Yes, merge it" "merge both now" "go ahead" "ok" "Approved." "ship it"; do
  expect_eq "a yes to merging passes: $yes" passes "$(hold_after "$yes")"
done
for more in "ok rename the page" "go fix the footer" "sure, make the button green" "yes, do both" "ok go ahead and merge" "ok 改名" "..." "merge it but make the button green" "ok, also rename the page" "yes and tidy up" "ok don't merge" "good, merge it" "yes please do merge it for me now"; do
  expect_eq "more than a yes is an item: $more" held "$(hold_after "$more")"
done
{ typed_entry "add a sale badge"; typed_entry "yes, build it"; typed_entry "rename the page"; typed_entry "approve merge"; } > "$transcript"
rm -rf "$KC_QUEUE_DIR"
expect_contains "approve merge skips the review only: a waiting item still holds" "rename the page" "$(ask_guard guard-merge.sh 'KC_MERGE_APPROVED=1 gh pr merge 7')"
expect_eq "an older yes is an item as usual" held "$(hold_after "yes, merge it" "rename the page")"
hold_after "yes, merge it" > /dev/null
expect_contains "only the merge leaves it out" "yes, merge it" "$(ask_guard guard-hand-off.sh 'gh pr create --title t --body b')"

# --- a later approval, a broken list, verdicts and writes --------------------------------------------
write_plan() { printf '%s\n' "- [x] §SH17 approval: \"$1\"" '- path: docs/' '- step review: 1 | reason: a script' '- step qa: skip | reason: no screen' '- step video: skip | reason: no screen' > "$plan"; }
confirm_plan() { write_plan "$1"; typed_entry "$1" >> "$transcript"; bash "$scripts/process-plan.sh" approved --dir "$repo" --transcript "$transcript"; }
transcript="$work_dir/session-2.jsonl"
typed_entry "add a sale badge" > "$transcript"
expect_eq "the first approval stands" "" "$(confirm_plan "yes, build it")"
typed_entry "make it green" >> "$transcript"
expect_eq "the second approval stands" "" "$(confirm_plan "yes, wider plan")"
expect_eq "a second approval keeps what came before it" "typed	make it green" "$(queue list | cut -f2,3)"
# The branch's first approval, "yes, build it", was typed in the session above: here it is only an answer.
transcript="$work_dir/session-5.jsonl"
{ typed_entry "carry on with the badge"; typed_entry "yes, wider plan"; typed_entry "make it bigger"; typed_entry "yes, build it"; } > "$transcript"
expect_eq "an approval of an earlier session, typed again, hides nothing" "typed	make it bigger" "$(queue list | cut -f2,3)"
rm "${plan%.md}.stamp"; write_plan "yes, build it"

# --- a look-back keeps its yes in the branch's ledger, not in a plan ----------------------------------
unset KC_LEDGER_DIR
run_git_in "$repo" checkout -q -b lesson-badge
ledger_root=$(git -C "$repo" rev-parse --absolute-git-dir)/kc-ledger
ledger=$ledger_root/lesson-badge/lookback-feedback.tsv
mkdir -p "$ledger_root/lesson-badge" "$ledger_root/sale-badge"
transcript="$work_dir/session-6.jsonl"
{ typed_entry "add a sale badge"; typed_entry "make it green"; typed_entry "approve the look-back"; typed_entry "and check the footer"; } > "$transcript"
listed_from_task="make it green|approve the look-back|and check the footer"
list_texts() { queue list | cut -f3 | paste -sd '|' -; }
expect_eq "a look-back with no yes yet counts from the task" "$listed_from_task" "$(list_texts)"
printf 'F1\tone-off\tdone\napproved\tApprove the look-back\n' > "$ledger"
expect_eq "the look-back's yes starts its queue" "and check the footer" "$(list_texts)"
mkdir "$work_dir/ledger-elsewhere"
printf 'approved\tand check the footer about the look-back\n' > "$work_dir/ledger-elsewhere/lookback-feedback.tsv"
expect_eq "a ledger folder set by KC_LEDGER_DIR is the one read" "$listed_from_task" "$(KC_LEDGER_DIR="$work_dir/ledger-elsewhere" list_texts)"
printf 'approved\tmake it green\n' > "$ledger"
expect_eq "words that do not name the look-back start nothing" "$listed_from_task" "$(list_texts)"
printf 'approved\tyes, approve the look-back now\n' > "$ledger"
expect_eq "a yes nobody typed starts nothing" "$listed_from_task" "$(list_texts)"
printf 'approved\tapprove the look-back\n' | tee "$ledger" > "$ledger_root/sale-badge/lookback-feedback.tsv"
question='{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"q1","name":"AskUserQuestion","input":{}}]}}'
answer='{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"q1","content":"User has answered your questions: \"Is approve the look-back fine?\"=\"Approve the look-back\". You can now continue."}]}}'
{ typed_entry "add a sale badge"; typed_entry "make it green"; echo "$question"; echo "$answer"; typed_entry "and check the footer"; } > "$transcript"
expect_eq "a yes chosen as an answer starts the queue too" "and check the footer" "$(list_texts)"
queue add review "approve the look-back" > /dev/null
expect_eq "a comment with the same words is no yes" "and check the footer|approve the look-back" "$(list_texts)"
settle "$(get_id "approve the look-back")" answered "a comment" > /dev/null
{ typed_entry "add a sale badge"; echo "$question"; echo "${answer/Approve the look-back/Not yet}"; typed_entry "and check the footer"; } > "$transcript"
expect_contains "words only the question holds start nothing" "Not yet" "$(list_texts)"
# A task's branch that goes on to its look-back starts at the plan's yes only: what came before the look-back's stays.
run_git_in "$repo" checkout -q sale-badge
{ typed_entry "add a sale badge"; typed_entry "yes, build it"; typed_entry "make it green"; typed_entry "approve the look-back"; } > "$transcript"
expect_eq "with a plan's yes in the session, the queue starts there" "make it green|approve the look-back" "$(list_texts)"
{ typed_entry "carry on with the badge"; typed_entry "make it green"; typed_entry "approve the look-back"; } > "$transcript"
expect_eq "with a plan's yes in an earlier session, nothing asked in this one is hidden" "make it green|approve the look-back" "$(list_texts)"
rm -r "$ledger_root"

mkdir "$work_dir/bad-jq"
printf '#!/bin/sh\nexit 1\n' > "$work_dir/bad-jq/jq"
chmod +x "$work_dir/bad-jq/jq"
expect_eq "a ledger that fails is an unreadable queue" 2 "$(status_of env PATH="$work_dir/bad-jq:$PATH" bash "$scripts/feedback-queue.sh" check --transcript "$transcript" --dir "$repo")"

transcript="$work_dir/session-3.jsonl"
{ typed_entry "add a sale badge"; typed_entry "yes, build it"; typed_entry "make it green"; } > "$transcript"
green_id=$(get_id "make it green")
settle "$green_id" 'done' abc1234 > /dev/null
settle "$green_id" left "the design says red" > /dev/null
expect_contains "the last verdict for an id wins" "left: the design says red" "$(bash "$scripts/feedback-ledger.sh" list "$transcript" | queue annotate)"
for row in $(seq 40); do queue add qa "row $row" > /dev/null & done
wait
expect_eq "parallel adds keep every line" 40 "$(queue list | grep -c .)"

rm -rf "$KC_QUEUE_DIR"
{ typed_entry "add a sale badge"; typed_entry "yes, build it"; typed_entry "$(printf 'é%.0s' $(seq 200))"; } > "$transcript"
shown=$(queue check || true)
expect_eq "the shown text is cut at 160 characters" 160 "$(grep -o é <<< "$shown" | grep -c .)"
expect_eq "and never through a character" 0 "$(status_of iconv -f utf-8 -t utf-8 <<< "$shown")"
transcript="$work_dir/session-4.jsonl"

finish

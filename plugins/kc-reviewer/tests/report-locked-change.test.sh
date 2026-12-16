#!/usr/bin/env bash
# Tests that a repo under review is watched by its content (code-review §G13): an edit no guard can read in a call's text
# is reported right after that call, and review-lock.sh set-aside puts the content back so the round still closes.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
require_jq
scripts="$(dirname "$tests_dir")/scripts"
hook="$scripts/report-locked-change.sh"
lock="$scripts/review-lock.sh"

repo="$work_dir/shop"
round="$work_dir/anywhere/first look"
mkdir -p "$round"
git init -q -b main "$repo"
printf 'total=1\n' > "$repo/cart.sh"
printf 'badge\n' > "$repo/badge.txt"
printf '\000\001image' > "$repo/logo.png"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
echo 'total=2' > "$repo/cart.sh"
get_content() { (cd "$repo" && bash "$scripts/tree-hash.sh"); }

# report_after <tool> [<session>]: what the hook tells the session after a call.
report_after() { jq -nc --arg tool "$1" --arg session "${2:-s1}" '{hook_event_name: "PostToolUse", tool_name: $tool, session_id: $session}' | bash "$hook" | jq -r '.hookSpecificOutput.additionalContext'; }
last_status=0
run_lock() { last_status=0; last_output=$(bash "$lock" "$@" 2>&1) || last_status=$?; }

echo 'total=3' > "$repo/cart.sh"
expect_eq "no round is open: an edit is nobody's business" "" "$(report_after Bash)"
run_lock start "$round" "$repo"
locked_content=$(get_content)
expect_eq "§G13 a round with its files as they were says nothing" "" "$(report_after Bash)"

# However the edit was made: a helper, a deletion, a new file, a picture.
edit_by_helper() { echo 'total=4' > "$repo/cart.sh"; }
edit_by_helper
first_report=$(report_after REPL)
expect_contains "§G13 an edit by a helper is reported after the call" "its files changed: cart.sh" "$first_report"
expect_contains "§G13 with the way back" "set-aside \"$round\"" "$first_report"
expect_eq "§G13 the same content is reported once to a session" "" "$(report_after Poll)"
expect_contains "§G13 and once to another" "cart.sh" "$(report_after Bash s2)"
rm "$repo/badge.txt"
expect_contains "§G13 a deleted file is reported" "badge.txt" "$(report_after Bash)"
mkdir "$repo/orders" && echo 'refund' > "$repo/orders/refund.txt"
printf '\000\002other' > "$repo/logo.png"
expect_contains "§G13 so are a new file and a picture" "logo.png orders/refund.txt" "$(report_after Bash)"

# The edits come out, the round's content comes back, and the edits go in again after the round.
edited_content=$(get_content)
run_lock set-aside "$round"
expect_eq "§G13 the edits are set aside" "0 $locked_content" "$last_status $(get_content)"
expect_eq "§G13 nothing is left to report" "" "$(report_after Bash)"
run_lock set-aside "$round"
expect_contains "§G13 with nothing changed there is nothing to set aside" "nothing changed" "$last_output"
echo 'total=5' > "$repo/cart.sh"
run_lock set-aside "$round"
expect_eq "§G13 a second patch does not replace the first" "set-aside-1.patch set-aside-2.patch" "$(cd "$round" && printf '%s\n' *.patch | paste -sd ' ' -)"
rm "$round/review.lock"
git -C "$repo" apply "$round/set-aside-1.patch"
expect_eq "§G13 after the round the patch brings every edit back" "$edited_content" "$(get_content)"
expect_eq "a closed round reports nothing" "" "$(report_after Bash)"
run_lock set-aside "$round"
expect_eq "a round that is not open has nothing to set aside" 2 "$last_status"

# Another checkout is not this round's.
git -C "$repo" stash -q -u 2> /dev/null || run_git_in "$repo" stash -q -u
run_lock start "$round" "$repo"
git -C "$repo" worktree add -q "$work_dir/other" -b other
echo 'total=9' > "$work_dir/other/cart.sh"
expect_eq "§G13 an edit in another worktree is not reported" "" "$(report_after Bash)"

# Two rounds at once: opening one keeps the other, and forgets a round that closed.
mkdir "$work_dir/closed" "$work_dir/later"
bash "$lock" start "$work_dir/closed" "$work_dir/other" > /dev/null
rm "$work_dir/closed/review.lock"
bash "$lock" start "$work_dir/later" "$work_dir/other" > /dev/null
expect_eq "§G13 a second round keeps the first and drops a closed one" "$(printf '%s\n' "$round/review.lock" "$work_dir/later/review.lock" | sort)" "$(cat "$KC_REVIEW_LOCK_ROOT"/*.lock-path | sort)"
rm "$work_dir/later/review.lock"

# A lock no guard could see is no lock.
echo 'a file' > "$work_dir/not-a-folder"
mkdir "$work_dir/second"
last_status=0
last_output=$(KC_REVIEW_LOCK_ROOT="$work_dir/not-a-folder" bash "$lock" start "$work_dir/second" "$repo" 2>&1) || last_status=$?
expect_eq "§G13 a round that cannot be registered does not start" 2 "$last_status"
expect_contains "§G13 and says why" "no guard would see it" "$last_output"
expect_eq "§G13 and leaves no lock behind" no "$([ -e "$work_dir/second/review.lock" ] && echo yes || echo no)"
expect_eq "the hook runs after every tool that can change a file" "true" "$(jq '[.hooks.PostToolUse[] | select(.hooks[].command | contains("report-locked-change.sh")) | .matcher | split("|")] | flatten | contains(["Bash", "Write", "Edit", "MultiEdit", "NotebookEdit", "REPL", "Poll"])' "$(dirname "$tests_dir")/hooks/hooks.json")"

finish

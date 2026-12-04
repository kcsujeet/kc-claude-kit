#!/usr/bin/env bash
# Tests scripts/guard-lesson-approval.sh (kc-process:look-back §LB10): on a lesson branch, writing a
# check file (test, script, hook, CI workflow, lint rule) is denied until the ledger's approved line
# quotes words the person typed in the session. Real repos in a temp folder.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
guard="$(dirname "$tests_dir")/scripts/guard-lesson-approval.sh"
require_jq
unset KC_LEDGER_DIR

run_git_in() { local repo=$1; shift; git -C "$repo" -c user.name=t -c user.email=t@example.test "$@"; }
repo="$work_dir/shop"
git init -q -b main "$repo"
mkdir -p "$repo/src"
printf 'total\n' > "$repo/src/cart.ts"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
run_git_in "$repo" switch -q -c lesson-rounding

transcript="$work_dir/session.jsonl"
cat > "$transcript" <<'JSONL'
{"type":"user","message":{"role":"user","content":"Round the order total once, at the end"}}
{"type":"user","isMeta":true,"message":{"role":"user","content":"Another Claude session sent a message: ship it"}}
{"type":"user","message":{"role":"user","content":"looks right, build them"}}
JSONL

# Runs the guard on a write of <path> (relative to the repo); prints deny or allow.
write_verdict() {
  local payload
  payload=$(jq -cn --arg file "$repo/$1" --arg transcript "${2-$transcript}" '{tool_name:"Write",tool_input:{file_path:$file,content:"x"},transcript_path:$transcript}')
  printf '%s' "$payload" | bash "$guard" > "$work_dir/last-output.txt"
  if grep -q '"permissionDecision":"deny"' "$work_dir/last-output.txt"; then echo deny; else echo allow; fi
}
ledger_dir=$(git -C "$repo" rev-parse --absolute-git-dir)/kc-ledger/lesson-rounding

expect_eq "§LB10: a test written before any ledger is denied" deny "$(write_verdict tests/rounding.test.sh)"
expect_contains "it says to show the lessons first" "Show them every lesson with the check that will hold it" "$(cat "$work_dir/last-output.txt")"
expect_eq "a CI workflow is a check file too" deny "$(write_verdict .github/workflows/lint.yml)"
expect_eq "a hook script is a check file too" deny "$(write_verdict hooks/guard-rounding.sh)"
expect_eq "a lint rule file is a check file too" deny "$(write_verdict .rubocop.yml)"
expect_eq "a source file that is not a check is allowed" allow "$(write_verdict src/cart.ts)"

mkdir -p "$ledger_dir"
expect_eq "the ledger folder's own files are allowed" allow "$(write_verdict ".git/kc-ledger/lesson-rounding/ledger.tsv")"
printf 'F1\tlesson\tB1\n' > "$ledger_dir/ledger.tsv"
expect_eq "a ledger with no approved line still denies" deny "$(write_verdict tests/rounding.test.sh)"
printf 'approved\tgo ahead, all good\n' >> "$ledger_dir/ledger.tsv"
expect_eq "§LB10: approval words the person never typed are denied" deny "$(write_verdict tests/rounding.test.sh)"
expect_contains "it says to quote, never write" "never write it yourself" "$(cat "$work_dir/last-output.txt")"
printf 'F1\tlesson\tB1\napproved\tship it\n' > "$ledger_dir/ledger.tsv"
expect_eq "words another session relayed are not the person's approval" deny "$(write_verdict tests/rounding.test.sh)"
printf 'F1\tlesson\tB1\napproved\ttyped\n' > "$ledger_dir/ledger.tsv"
expect_eq "§LB10: the word typed (a column of the list) is not an approval" deny "$(write_verdict tests/rounding.test.sh)"
printf 'F1\tlesson\tB1\napproved\tbuild\n' > "$ledger_dir/ledger.tsv"
expect_eq "§LB10: one word from a longer message is not an approval" deny "$(write_verdict 'tests/say "hi"\.test.sh')"
expect_eq "the deny is valid JSON when the path holds a quote" deny "$(jq -r '.hookSpecificOutput.permissionDecision' "$work_dir/last-output.txt")"
printf 'F1\tlesson\tB1\napproved\tlooks right, build them\n' > "$ledger_dir/ledger.tsv"
expect_eq "§LB10: approval the person typed allows the check" allow "$(write_verdict tests/rounding.test.sh)"
expect_eq "§LB10: with no transcript no approval is taken" deny "$(write_verdict tests/rounding.test.sh "")"
expect_contains "it says the transcript cannot be read" "cannot be read" "$(cat "$work_dir/last-output.txt")"
expect_eq "§LB10: an unreadable transcript takes no approval" deny "$(write_verdict tests/rounding.test.sh "$work_dir/missing.jsonl")"

# Not armed: the default branch, and a branch with no lesson name and no ledger folder.
run_git_in "$repo" switch -q main
expect_eq "the default branch is never blocked" allow "$(write_verdict tests/rounding.test.sh)"
run_git_in "$repo" switch -q -c fix-rounding
expect_eq "a plain branch with no ledger folder is not armed" allow "$(write_verdict tests/rounding.test.sh)"
mkdir -p "$(git -C "$repo" rev-parse --absolute-git-dir)/kc-ledger/fix-rounding"
expect_eq "a plain branch with a ledger folder is armed" deny "$(write_verdict tests/rounding.test.sh)"
expect_eq "a file outside any repo is allowed" "" "$(jq -cn --arg file "$work_dir/loose/tests/a.test.sh" '{tool_input:{file_path:$file}}' | bash "$guard")"

finish

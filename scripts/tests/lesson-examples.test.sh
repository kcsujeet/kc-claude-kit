#!/usr/bin/env bash
# Runs every example of a lesson's ledger line through the lesson's own check, twice. scripts/tests/lesson-examples.tsv
# lists each example with its scenario (scripts/tests/lesson-examples/scenarios.sh) and the message the failing run
# must print. The failing input must make the check exit non-zero with that message, and its fixed twin must make the
# check exit 0. A lesson needs three or more distinct examples. Fixtures: lesson-examples/verify/ (verdict files) and
# the plugin test folders the scenarios name (shape designs, recall cases).
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
KIT=$(dirname "$(dirname "$tests_dir")")
EXAMPLES="$tests_dir/lesson-examples"
table="$tests_dir/lesson-examples.tsv"
TMPDIR=$(mktemp -d)
export TMPDIR
trap 'rm -rf "$TMPDIR"' EXIT
command -v jq >/dev/null 2>&1 || { echo "jq is needed"; exit 1; }
# shellcheck source=lesson-examples/scenarios.sh
. "$EXAMPLES/scenarios.sh"

failures=0
passes=0
rows=0
report() { if [ "$1" = ok ]; then echo "ok   $2"; passes=$((passes + 1)); else echo "FAIL $2"; failures=$((failures + 1)); fi; }

while IFS=$'\t' read -r lesson example scenario expected; do
  [ -n "$lesson" ] || continue
  rows=$((rows + 1))
  failing_output=$( (sc_"$scenario" fail) 2>&1 ) && failing_status=0 || failing_status=$?
  if [ "$failing_status" -ne 0 ] && printf '%s' "$failing_output" | grep -qF -- "$expected"; then
    report ok "$lesson: $example: the failing input fails with \"$expected\""
  else
    report FAIL "$lesson: $example: the failing input exited $failing_status without \"$expected\": $failing_output"
  fi
  passing_output=$( (sc_"$scenario" pass) 2>&1 ) && passing_status=0 || passing_status=$?
  if [ "$passing_status" -eq 0 ]; then
    report ok "$lesson: $example: the fixed twin passes"
  else
    report FAIL "$lesson: $example: the fixed twin exited $passing_status: $passing_output"
  fi
done < "$table"

for lesson in L1 L2 L2b L4a L4b; do
  count=$(cut -f1,2 "$table" | grep -c "^$lesson	")
  unlike=$(cut -f1,2 "$table" | grep "^$lesson	" | sort -u | wc -l | tr -d ' ')
  if [ "$count" -ge 3 ] && [ "$unlike" -eq "$count" ]; then report ok "$lesson has $count distinct examples"; else report FAIL "$lesson needs 3 or more distinct examples, has $count"; fi
done

echo "$rows rows run, $passes passed, $failures failed"
[ "$failures" -eq 0 ]

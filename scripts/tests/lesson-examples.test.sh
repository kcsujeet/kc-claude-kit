#!/usr/bin/env bash
# Runs every example of a lesson's ledger line through the lesson's own check, twice. scripts/tests/lesson-examples.tsv
# lists each example with its scenario (scripts/tests/lesson-examples/scenarios.sh) and the message the failing run
# must print. The failing input must make the check exit non-zero with that message, and its fixed twin must make the
# check exit 0. A lesson needs three or more distinct scenarios (rows sharing a scenario count once). Fixtures: lesson-examples/verify/ (verdict files) and
# the plugin test folders the scenarios name (shape designs, recall cases).
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
KIT=$(dirname "$(dirname "$tests_dir")")
EXAMPLES="$tests_dir/lesson-examples"
lessons_table="$tests_dir/lesson-examples.tsv"
min_distinct_scenarios=3
TMPDIR=$(mktemp -d)
export TMPDIR
trap 'rm -rf "$TMPDIR"' EXIT
command -v jq >/dev/null 2>&1 || { echo "jq is needed"; exit 1; }
# shellcheck source=lesson-examples/scenarios.sh
. "$EXAMPLES/scenarios.sh"

failures=0
passes=0
row_count=0
report() { if [ "$1" = ok ]; then echo "ok   $2"; passes=$((passes + 1)); else echo "FAIL $2"; failures=$((failures + 1)); fi; }

while IFS=$'\t' read -r lesson example scenario expected; do
  [ -n "$lesson" ] || continue
  row_count=$((row_count + 1))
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
done < "$lessons_table"

# describe_distinct_scenarios <table> <lesson>: "ok" or "FAIL", a tab, and what the table holds for the lesson. An example
# counts once per scenario: two rows driving one scenario prove one case.
describe_distinct_scenarios() {
  local distinct_example_count
  distinct_example_count=$(cut -f1,3 "$1" | grep "^$2	" | sort -u | wc -l | tr -d ' ')
  if [ "$distinct_example_count" -ge "$min_distinct_scenarios" ]; then
    printf 'ok\t%s has %s distinct scenarios\n' "$2" "$distinct_example_count"
  else
    printf 'FAIL\t%s needs %s or more distinct scenarios, has %s\n' "$2" "$min_distinct_scenarios" "$distinct_example_count"
  fi
}
for lesson in L1 L2 L2b L4a L4b; do
  distinct_result=$(describe_distinct_scenarios "$lessons_table" "$lesson")
  report "${distinct_result%%$'\t'*}" "${distinct_result#*$'\t'}"
done
# Three rows that share two scenarios are two examples, not three.
printf 'LX\ta\tone\tm\nLX\tb\tone\tm\nLX\tc\ttwo\tm\n' > "$TMPDIR/repeated.tsv"
repeated_result=$(describe_distinct_scenarios "$TMPDIR/repeated.tsv" LX)
if [ "$repeated_result" = "$(printf 'FAIL\tLX needs %s or more distinct scenarios, has 2' "$min_distinct_scenarios")" ]; then
  report ok "rows sharing a scenario count once"
else
  report FAIL "rows sharing a scenario counted more than once: $repeated_result"
fi

echo "$row_count rows run, $passes passed, $failures failed"
[ "$failures" -eq 0 ]

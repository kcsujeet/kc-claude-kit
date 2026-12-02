#!/usr/bin/env bash
# Tests that every example on a lesson's ledger line is backed by a pair of cases: one the lesson's check fails
# and one it passes (its fixed twin). scripts/tests/lesson-examples.tsv lists each example with the test file and
# case label of the failing case and of the passing one (and the fixture folder, when it has one). A lesson
# needs three or more unlike examples; each case label must still be written in its test file, so a renamed or
# deleted case breaks the pairing. The cases themselves run in their own test files in CI.
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
repo_root=$(dirname "$(dirname "$tests_dir")")
table="$tests_dir/lesson-examples.tsv"

failures=0
passes=0
report() { if [ "$1" = ok ]; then echo "ok   $2"; passes=$((passes + 1)); else echo "FAIL $2"; failures=$((failures + 1)); fi; }

while IFS=$'\t' read -r lesson example fail_file fail_label pass_file pass_label fixture; do
  [ -n "$lesson" ] || continue
  if grep -qF -- "$fail_label" "$repo_root/$fail_file" 2>/dev/null; then report ok "$lesson: $example: a failing case exists"; else report FAIL "$lesson: $example: no case \"$fail_label\" in $fail_file"; fi
  if grep -qF -- "$pass_label" "$repo_root/$pass_file" 2>/dev/null; then report ok "$lesson: $example: a passing twin exists"; else report FAIL "$lesson: $example: no case \"$pass_label\" in $pass_file"; fi
  if [ -n "$fixture" ]; then
    if [ -d "$repo_root/$fixture" ]; then report ok "$lesson: $example: fixture $fixture exists"; else report FAIL "$lesson: $example: no fixture folder $fixture"; fi
  fi
done < "$table"

for lesson in L1 L2 L2b L4a L4b; do
  count=$(cut -f1,2 "$table" | grep -c "^$lesson	")
  unlike=$(cut -f1,2 "$table" | grep "^$lesson	" | sort -u | wc -l | tr -d ' ')
  if [ "$count" -ge 3 ] && [ "$unlike" -eq "$count" ]; then report ok "$lesson has $count distinct examples"; else report FAIL "$lesson needs 3 or more distinct examples, has $count"; fi
done

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

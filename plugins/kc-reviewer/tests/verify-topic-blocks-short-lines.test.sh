#!/usr/bin/env bash
# Tests the short lines of a topic block (code-review §V13) and the class box (correctness §B10) in
# verify-topic-blocks.sh: rules that passed are listed by id on PASSED:, a rule left out is still refused, and
# a place with the same bug is never set aside as out of scope.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/verify-topic-blocks.sh"
checklists="$work_dir/checklists"
mkdir -p "$checklists/naming" "$checklists/correctness"
printf -- '- [ ] §N1 a\n- [ ] §N2 b\n- [ ] §N3 c\n' > "$checklists/naming/SKILL.md"
printf -- '- [ ] §B1 a\n- [ ] §B10 b\n' > "$checklists/correctness/SKILL.md"
export KC_TOPIC_CHECKLIST_ROOT=$checklists

repo="$work_dir/repo"
git init -q -b main "$repo"
printf 'a\n' > "$repo/cart.txt"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
printf 'a\nb\n' > "$repo/cart.txt"
run_git_in "$repo" commit -qam change
head_sha=$(run_git_in "$repo" rev-parse HEAD)
round="$work_dir/round"
mkdir -p "$round"
run_git_in "$repo" diff --src-prefix=a/ --dst-prefix=b/ HEAD~1 HEAD > "$round/review.diff"
echo cart.txt > "$round/changed-files.txt"
printf 'HEAD_SHA=%s\nBASE=%s\n' "$head_sha" "$(run_git_in "$repo" rev-parse HEAD~1)" > "$round/meta.env"

last_status=0
check_block() {
  local topic=$1
  shift
  last_status=0
  last_output=$(printf '%s\n' "TOPIC: $topic" "$@" | bash "$script" --own-block --stdin --topics "$topic" "$round" "$repo" 2>&1) || last_status=$?
}

check_block naming 'STATUS: PASS' 'PASSED: §N1, §N2' 'NOT APPLICABLE: §N3' 'FINDINGS:' '- none'
expect_eq "§V13 passed and not-applicable rules listed by id pass" 0 "$last_status"
check_block naming 'STATUS: PASS' 'PASSED: §N1' '  §N2 §N3' 'FINDINGS:' '- none'
expect_eq "§V13 a list wrapped on the next line counts" 0 "$last_status"
check_block naming 'STATUS: PASS' 'PASSED: §N1, §N2' 'FINDINGS:' '- none'
expect_eq "§V13 a rule on no line is refused" 1 "$last_status"
expect_contains "§V13 and is named" "has no verdict for N3" "$last_output"
check_block naming 'STATUS: PASS' 'PASSED: §N1 to §N3' 'FINDINGS:' '- none'
expect_contains "§V13 a range is not a list of rules" "\"to\" on the PASSED: line is not a box id" "$last_output"
check_block naming 'STATUS: FAIL' 'PASSED: §N1, §N2, §N3' 'BOXES:' '- [FAIL] §N2: cart.txt:2 says nothing about its role' 'FINDINGS:' '- 🟡 cart.txt:2: rename it.'
expect_contains "§V13 one rule with two verdicts is refused" "§N2 is both PASS and FAIL" "$last_output"
check_block naming 'STATUS: PASS' 'PASSED: §N1, §N3' 'BOXES:' '- [FAIL] §N2: cart.txt:2 says nothing about its role' 'FINDINGS:' '- 🟡 cart.txt:2: rename it.'
expect_contains "§V13 a FAIL box still fails a block that says PASS" "says STATUS: PASS but 1 box(es) are FAIL" "$last_output"
check_block naming 'STATUS: PASS (N/A)' 'NOT APPLICABLE: §N1, §N2, §N3' 'FINDINGS:' '- none'
expect_eq "§V13 a topic where no rule applies passes" 0 "$last_status"
check_block naming 'STATUS: PASS' 'PASSED: §N1, §N3' 'BOXES:' '- [PASS] §N2: grepped flags: 2 hits: cart.txt:1 ok' 'FINDINGS:' '- none'
expect_contains "§V13 a count still needs its verdict per hit" "has 1 per-hit verdict(s)" "$last_output"

check_class_box() { check_block correctness 'STATUS: PASS' 'PASSED: §B1' 'BOXES:' "- [PASS] §B10: cause: a price read before tax; searched prices: $1" 'FINDINGS:' '- none'; }
for aside in 'the receipt email has it too, not in scope' 'the export has it, out of scope' 'the invoice page has it, left for a follow-up' 'the refund job has it, a separate ticket' 'the export has it, outside the diff' 'the export has it, outside this change, and is not safe'; do
  check_class_box "$aside"
  expect_contains "§B10 the same bug elsewhere is never set aside: $aside" "the same bug elsewhere is never out of scope" "$last_output"
done
check_class_box 'the receipt email reads it after tax, so it is safe'
expect_eq "§B10 a place said to be safe, and why, passes" 0 "$last_status"
check_class_box 'the receipt email, outside the diff, reads it after tax, so it is safe'
expect_eq "§B10 so does one that also says it is outside the diff" 0 "$last_status"
check_block correctness 'STATUS: PASS' 'PASSED: §B1, §B10' 'FINDINGS:' '- none'
expect_contains "§B10 cannot pass by id alone" "grade it in BOXES:, naming the cause" "$last_output"
check_block correctness 'STATUS: PASS' 'PASSED: §B1' 'NOT APPLICABLE: §B10' 'FINDINGS:' '- none'
expect_eq "§B10 is not applicable when the diff fixes no bug" 0 "$last_status"

finish

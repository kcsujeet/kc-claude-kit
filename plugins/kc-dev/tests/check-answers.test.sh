#!/usr/bin/env bash
# Tests skills/review/scripts/check-answers.sh: a scan hit nobody answered and a finding the report leaves out
# are each named, and a review that answers everything passes.
# shellcheck disable=SC2016 # the backticks around a path are part of the text
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
check=$plugin_dir/skills/review/scripts/check-answers.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

run_check() { local output status=0; output=$(bash "$check" "$@" 2>&1) || status=$?; if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi; }
# start_review: a folder with five hits of two scans, all answered, one finding, and a report that holds it.
start_review() {
  rm -rf "$work_dir/review"
  mkdir "$work_dir/review"
  cat > "$work_dir/review/scans.txt" <<'SCANS'
## naming-and-or-chains (3)
[1] src/orders/form.ts:8:   const isLate = isOpen && Boolean(due && sent && due < sent)
[2] src/orders/form.ts:12:   enabled: !isNew || isLate
[3] src/orders/list.ts:4:   if (isOpen && hasItems) {
## clarity-as-casts (2)
[4] src/orders/list.ts:9:   const id = raw as string
[5] ... 7 more: bash "scans/clarity/as-casts.sh" "change.diff"
SCANS
  printf '1-2 finding src/orders/form.ts:8\n3 fine: two named conditions, read on sight\n' > "$work_dir/review/answers-rules.txt"
  printf '4, 5 fine: the library types it as unknown\n' > "$work_dir/review/answers-bugs-1.txt"
  printf -- '- 🟡 `src/orders/form.ts:8` Four conditions in one. Name each.\n' > "$work_dir/review/findings-rules.md"
  printf 'none\n' > "$work_dir/review/findings-bugs-1.md"
  printf -- '- 🟡 `src/orders/form.ts:8` Hard to read. Name each part.\n' > "$work_dir/report.md"
}
review=$work_dir/review
report=$work_dir/report.md

start_review
expect_eq "every hit answered and every finding reported passes" clean "$(run_check "$review" "$report")"

rm "$review/answers-rules.txt"
output=$(run_check "$review" "$report")
expect_contains "a hit nobody answered is named with its line" "hit 2 has no answer: naming-and-or-chains: src/orders/form.ts:12:" "$output"
expect_eq "and only those" 3 "$(grep -c 'has no answer' <<< "$output")"

start_review
sed -i.bak 's/^4, 5/4/' "$review/answers-bugs-1.txt"
expect_contains "the hits a scan left out need an answer too" "hit 5 has no answer" "$(run_check "$review")"

start_review
echo '- Nothing found.' > "$report"
expect_contains "a finding the report leaves out is named" "src/orders/form.ts:8 is not in the report" "$(run_check "$review" "$report")"
expect_eq "without a report only the answers are checked" clean "$(run_check "$review")"
echo '**Dropped:** `src/orders/form.ts:8` four conditions: the names say it all' > "$report"
expect_eq "one dropped by name passes" clean "$(run_check "$review" "$report")"
echo '- 🟡 `src/orders/form.ts:88` Hard to read.' > "$report"
expect_contains "a longer line number is another place" "is not in the report" "$(run_check "$review" "$report")"
echo '- 🟡 `old/src/orders/form.ts:8` Hard to read.' > "$report"
expect_contains "a longer path is another file" "is not in the report" "$(run_check "$review" "$report")"

start_review
printf -- '- 🟠 `src/orders/pay.ts:3` A failed payment is lost.\n' > "$review/findings-bugs-2.md"
expect_contains "a finding no scan pointed at counts too" "findings-bugs-2.md: src/orders/pay.ts:3 is not in the report" "$(run_check "$review" "$report")"
printf -- '- 🟡 `%s/checkout/src/orders/form.ts:8` Hard to read.\n' "$review" > "$review/findings-bugs-2.md"
expect_eq "a full path into the checkout is read from the repo root" clean "$(run_check "$review" "$report")"
printf -- '- 🟡 The names are unclear.\n' > "$review/findings-bugs-2.md"
expect_contains "a finding without a place is named" "a finding names no" "$(run_check "$review" "$report")"

start_review
echo '1-5 fine: looks right' > "$review/answers-rules.txt"
expect_contains "one reason for hits of two scans fails" "gives hits of 2 scans one answer" "$(run_check "$review")"
echo '1-3 fine:' > "$review/answers-rules.txt"
expect_contains "an answer without a reason fails" "cannot read \"1-3 fine:\"" "$(run_check "$review")"
echo '1-3 finding' > "$review/answers-rules.txt"
expect_contains "a finding without its place fails" "cannot read \"1-3 finding\"" "$(run_check "$review")"
printf '1-3 fine: named conditions\n9 fine: no such hit\n' > "$review/answers-rules.txt"
expect_contains "a number that is no hit fails" "there is no hit 9" "$(run_check "$review")"

: > "$review/scans.txt"
rm "$review"/answers-*
expect_eq "a change with no hits needs no answers" clean "$(run_check "$review" "$report")"

status=0; bash "$check" > /dev/null 2>&1 || status=$?
expect_eq "no folder is a usage error" 2 "$status"
status=0; bash "$check" "$work_dir" > /dev/null 2>&1 || status=$?
expect_eq "a folder without scans.txt is a usage error" 2 "$status"

exit "$failures"

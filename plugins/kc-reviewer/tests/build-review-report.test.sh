#!/usr/bin/env bash
# The expected report lines hold literal backticks.
# shellcheck disable=SC2016
# Tests scripts/build-review-report.sh: the report's verdict and findings come from the reviewers' saved reports,
# only for a closed round; a line both bug reviewers cite is one finding; a finding leaves the report only through
# dropped.txt, with a reason.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
build_script="$(dirname "$tests_dir")/scripts/build-review-report.sh"

round=$work_dir/round-1
mkdir -p "$round/verdicts"
printf 'HEAD_SHA=abcdef1234567890\n' > "$round/meta.env"
# write_report <file> <name> [<finding line>...]
write_report() {
  local path=$1 name=$2
  shift 2
  { printf 'REVIEW: %s\nFINDINGS:\n' "$name"; if [ "$#" -gt 0 ]; then printf '%s\n' "$@"; else echo '- none'; fi; } > "$path"
}
write_report "$round/verdicts/bugs-1.txt" bugs-1 '- 🟠 src/shop/total.ts:4 (correctness): an empty cart totals undefined. Start at 0.'
write_report "$round/verdicts/bugs-2.txt" bugs-2 '- 🔴 src/shop/total.ts:L4 (correctness): the tax is added twice. Add it once.' '- 🟠 src/shop/order.ts:9 (security): any id is read. Check the owner.'
write_report "$round/verdicts/rules.txt" rules '- 🟡 src/shop/card.ts:2@abcdef1 (naming): use name and email.'
run_build() { bash "$build_script" "$round" 2>&1 || true; }

expect_contains "no report before the round is closed" "close the round with check-review-round.sh first" "$(run_build)"
printf 'SOURCE: check-review-round.sh\n' > "$round/verdicts/verification.txt"
report=$(run_build)
expect_eq "findings are grouped by reviewer, one line both bug reviewers cite printed once with the higher severity and both texts" \
  '**Head:** `abcdef1` · **Verdict:** ❌ FAILED (3 finding(s))

**Bugs 1:**
- 🔴 `src/shop/total.ts:L4` (correctness): an empty cart totals undefined. Start at 0. Also: the tax is added twice. Add it once. (found by both)

**Bugs 2:**
- 🟠 `src/shop/order.ts:L9` (security): any id is read. Check the owner.

**Rules:**
- 🟡 `src/shop/card.ts:L2` (naming): use name and email. (non-blocking)' "$report"

printf 'src/shop/order.ts:9\tthe route checks the owner\n' > "$round/dropped.txt"
report=$(run_build)
expect_contains "a dropped finding is on a Dropped: line with its reason" 'Dropped: `src/shop/order.ts:L9` (security) any id is read. Check the owner. Reason: the route checks the owner.' "$report"
expect_not_contains "and not under its reviewer" "**Bugs 2:**" "$report"
printf 'src/shop/order.ts:9\tnot needed\n' > "$round/dropped.txt"
expect_contains "a drop with a reason under three words is refused" "dropped.txt: src/shop/order.ts:9 has no reason of three or more words" "$(run_build)"
printf 'src/other.ts:9\tnothing found on this line\n' > "$round/dropped.txt"
expect_contains "a drop that names no finding is refused" "dropped.txt: src/other.ts:9 names no finding of this round" "$(run_build)"
printf 'order line nine\tthe route checks the owner\n' > "$round/dropped.txt"
expect_contains "a drop with no path:line is refused" "names no path:line" "$(run_build)"
printf '# why these were left out\n\nsrc/shop/order.ts:9\tthe route checks the owner\n' > "$round/dropped.txt"
report=$(run_build)
expect_contains "a comment line and a blank line are ignored, and the dropped finding is not counted" '❌ FAILED (2 finding(s))' "$report"
expect_contains "it is on its Dropped: line" 'Dropped: `src/shop/order.ts:L9`' "$report"
expect_not_contains "and not in the list" '- 🟠 `src/shop/order.ts:L9`' "$report"
rm "$round/dropped.txt"

status=0
bash "$build_script" > /dev/null 2>&1 || status=$?
expect_eq "no argument is a usage error" 2 "$status"

write_report "$round/verdicts/bugs-1.txt" bugs-1
write_report "$round/verdicts/bugs-2.txt" bugs-2
write_report "$round/verdicts/rules.txt" rules
expect_contains "a clean round passes" '**Verdict:** ✅ PASSED' "$(run_build)"
write_report "$round/skeptic.txt" skeptic '- 🔴 src/shop/badges.ts:1 (skeptic): delete: a wrapper around one comparison. Inline it.'
report=$(run_build)
expect_contains "a skeptic finding fails the review" '❌ FAILED (1 finding(s))' "$report"
expect_contains "it is listed under Skeptic:" $'**Skeptic:**\n- 🔴 `src/shop/badges.ts:L1` (skeptic): delete: a wrapper around one comparison. Inline it.' "$report"

finish

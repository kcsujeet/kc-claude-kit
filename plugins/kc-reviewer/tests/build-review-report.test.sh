#!/usr/bin/env bash
# The expected report lines hold literal backticks.
# shellcheck disable=SC2016
# Tests scripts/build-review-report.sh: the report's verdict, topic table and findings come from the
# saved topic blocks, each finding with the box ids that fail on its line, only after the verifier
# passes; a finding leaves the report only through dropped.txt, with a reason.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
build_script="$(dirname "$tests_dir")/scripts/build-review-report.sh"

# The script runs verify-topic-blocks.sh from its own folder; a stand-in passes or fails on demand.
scripts_copy=$work_dir/scripts
mkdir -p "$scripts_copy/lib"
cp "$build_script" "$scripts_copy/"
cp "$(dirname "$build_script")/lib/box-id.sh" "$scripts_copy/lib/"
cat > "$scripts_copy/verify-topic-blocks.sh" <<'STUB'
#!/usr/bin/env bash
if [ -f "$VERIFY_PROBLEM_FILE" ]; then cat "$VERIFY_PROBLEM_FILE"; exit 1; fi
echo "TOPIC: verification"
STUB
export VERIFY_PROBLEM_FILE=$work_dir/verify-problem.txt

round=$work_dir/round-1
mkdir -p "$round/verdicts"
printf 'HEAD_SHA=abcdef1234567890\n' > "$round/meta.env"
cat > "$round/verdicts/scope.txt" <<'EOF'
SCOPE:
BOXES:
- [PASS] §G1: local diff, no other pull request listed
EOF
cat > "$round/verdicts/structure.txt" <<'EOF'
REVIEWER: reviewer-structure
TOPIC: structure
STATUS: FAIL
BOXES:
- [PASS] §S1: one unit per file in src/catalog/bundlePrice.ts:4
- [FAIL] §S23: src/catalog/bundleLabel.ts:4 sits with two more bundle files in a 16-file folder
- [FAIL] §S5: src/shipping/carrierName.ts:L4 is a switch that picks a string; src/catalog/bundleLabel.ts:4 too
FINDINGS:
- 🟠 src/catalog/bundleLabel.ts:4@abcdef1: group the bundle files in src/catalog/bundle/.
- 🟠 `src/shipping/carrierName.ts:L4`: use a lookup.
EOF
cat > "$round/verdicts/naming.txt" <<'EOF'
TOPIC: naming
STATUS: FAIL
BOXES:
- [FAIL] §N4: src/notifications/customerCard.ts:2 repeats the owner type in each field
FINDINGS:
- 🟡 src/notifications/customerCard.ts:2: use name and email. (fails safe)
EOF
cat > "$round/verdicts/testing.txt" <<'EOF'
TOPIC: testing
STATUS: PASS (N/A)
BOXES:
- [N/A] §T1: no behaviour changed in this round
FINDINGS:
- none
EOF
run_build() { bash "$scripts_copy/build-review-report.sh" "$round" "$work_dir" 2>&1 || true; }

report=$(run_build)
expect_eq "the verifier's passing output is saved as the verification record" "TOPIC: verification" "$(cat "$round/verdicts/verification.txt")"
printf 'REVIEWER: judge-1\nTOPIC: verification\n' > "$round/verdicts/verification.txt"
run_build >/dev/null
expect_eq "a judge's stamp on an unchanged record is kept" "REVIEWER: judge-1" "$(head -n 1 "$round/verdicts/verification.txt")"
expect_contains "the head line carries the short sha and the failing count" '**Head:** `abcdef1` · **Verdict:** ❌ FAILED (2 topic(s) failing)' "$report"
expect_contains "a finding carries the ids of every FAIL box that cites its line" '- 🟠 `src/catalog/bundleLabel.ts:L4` (§S23, §S5): group the bundle files in src/catalog/bundle/.' "$report"
expect_contains "a backticked L-numbered finding is matched by base name and line" '- 🟠 `src/shipping/carrierName.ts:L4` (§S5): use a lookup.' "$report"
expect_contains "a style finding is marked non-blocking before fails safe" '- 🟡 `src/notifications/customerCard.ts:L2` (§N4): use name and email. (non-blocking) (fails safe)' "$report"
sed -i.bak 's/^- \[FAIL\] §N4: .*/- [FAIL] §N4: field names repeat the owner type/' "$round/verdicts/naming.txt"
expect_contains "a topic with one FAIL box gives its id to a finding the box does not cite" '`src/notifications/customerCard.ts:L2` (§N4)' "$(run_build)"
sed -i.bak 's/^- \[FAIL\] §N4: .*/- [FAIL] N4: src\/notifications\/customerCard.ts:2 repeats the owner type in each field/' "$round/verdicts/naming.txt"
expect_contains "a FAIL box id written without its § is read, and shown with it" '`src/notifications/customerCard.ts:L2` (§N4)' "$(run_build)"
sed -i.bak 's/^- \[FAIL\] N4: /- [FAIL] N4a: /' "$round/verdicts/naming.txt"
expect_contains "a lettered box id is read whole" '`src/notifications/customerCard.ts:L2` (§N4a)' "$(run_build)"
expect_contains "a topic with no block is N/A" '| react | ⚪ N/A |' "$report"
expect_contains "a PASS (N/A) block is N/A" '| testing | ⚪ N/A |' "$report"
expect_contains "a failing topic is FAIL" '| structure | ❌ FAIL |' "$report"
expect_eq "the verification block is not a topic row" 1 "$(printf '%s\n' "$report" | grep -c '^| verification |')"

printf 'src/catalog/bundleLabel.ts:4\tthe repo keeps one unit per file\n' > "$round/dropped.txt"
report=$(run_build)
expect_contains "a dropped finding is on a Dropped: line with its reason" 'Dropped: `src/catalog/bundleLabel.ts:L4` (§S23, §S5) group the bundle files in src/catalog/bundle/. Reason: the repo keeps one unit per file.' "$report"
expect_eq "a dropped finding is not listed under its topic" 0 "$(printf '%s\n' "$report" | grep -c '^- 🟠 `src/catalog/bundleLabel')"

printf 'src/catalog/bundleLabel.ts:4\tnot needed\n' > "$round/dropped.txt"
expect_contains "a drop with a reason under three words is refused" "dropped.txt: bundleLabel.ts:4 has no reason of three or more words" "$(run_build)"
printf 'src/other.ts:9\tnothing found on this line\n' > "$round/dropped.txt"
expect_contains "a drop that names no finding is refused" "dropped.txt: other.ts:9 names no finding of this round" "$(run_build)"
rm "$round/dropped.txt"

cat >> "$round/verdicts/structure.txt" <<'EOF'
- 🟡 src/catalog/formatSku.ts:1: use a named export.
EOF
expect_contains "a finding no FAIL box cites is refused" "TOPIC: structure: no FAIL box cites src/catalog/formatSku.ts:L1" "$(run_build)"
sed -i.bak '/formatSku/d' "$round/verdicts/structure.txt"

echo "verdicts/: a sweep receipt is missing" > "$VERIFY_PROBLEM_FILE"
blocked=$(run_build)
expect_contains "the verifier's problems are printed" "verdicts/: a sweep receipt is missing" "$blocked"
expect_eq "no report is built while the verifier fails" 0 "$(printf '%s\n' "$blocked" | grep -c 'Verdict')"
rm "$VERIFY_PROBLEM_FILE"

cat > "$round/verdicts/structure.txt" <<'EOF'
TOPIC: structure
STATUS: PASS
BOXES:
- [PASS] §S1: one unit per file
FINDINGS:
- none
EOF
rm "$round/verdicts/naming.txt"
expect_contains "a clean round passes" '**Verdict:** ✅ PASSED' "$(run_build)"
printf 'SKEPTIC:\nUNITS:\n- new function src/shop/badges.ts:1 isOnSale: keep: used by both carts\nFINDINGS:\n- none\n' > "$round/skeptic.txt"
expect_contains "a skeptic block with no findings still passes" '**Verdict:** ✅ PASSED' "$(run_build)"
printf 'SKEPTIC:\nUNITS:\n- new function src/shop/badges.ts:1 isOnSale: finding: one expression\nFINDINGS:\n- `src/shop/badges.ts:L1` (§SK2) delete: a wrapper around one comparison.\n' > "$round/skeptic.txt"
skeptic_report=$(run_build)
expect_contains "a skeptic finding fails the review" '❌ FAILED (0 topic(s) failing, 1 skeptic finding(s))' "$skeptic_report"
expect_contains "a skeptic finding is listed under Skeptic:" '- `src/shop/badges.ts:L1` (§SK2) delete: a wrapper around one comparison.' "$skeptic_report"
rm "$round/skeptic.txt"
printf -- '- [FAIL] §G2: the diff also renames the cart\n' >> "$round/verdicts/scope.txt"
expect_contains "a failing scope box fails the review" '❌ FAILED (0 topic(s) failing, 1 scope box(es) FAIL)' "$(run_build)"

finish

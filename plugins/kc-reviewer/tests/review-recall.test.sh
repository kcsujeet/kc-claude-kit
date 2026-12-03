#!/usr/bin/env bash
# Tests scripts/review-recall.sh: the recall benchmark. validate checks the cases, score counts the expected
# findings a review's verdict blocks name (path within the window), record writes the committed score file, and
# check-record is what CI runs with no model and no key: it fails on changed cases, a hand-edited score, a
# dropped score or a deleted record.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/review-recall.sh"
shipped_cases="$tests_dir/recall/cases"

last_output=""
last_status=0
run() {
  last_status=0
  last_output=$(bash "$script" "$@" 2>&1) || last_status=$?
}

# --- the shipped cases ---------------------------------------------------------------------------
run validate "$shipped_cases"
expect_eq "validate: the shipped cases are valid" 0 "$last_status"
expect_eq "validate: and print nothing" "" "$last_output"
shipped_case_dirs=("$shipped_cases"/*/)
expect_eq "five shipped cases, one per class" 5 "${#shipped_case_dirs[@]}"
for class in moved-file-new-code single-purpose-prop guard-missing-on-sibling filter-drops-operator cast-silences-type; do
  expect_eq "the $class case has a diff and expected findings" yes "$([ -s "$shipped_cases/$class/review.diff" ] && [ -s "$shipped_cases/$class/expected.tsv" ] && echo yes || echo no)"
done

# --- validate catches bad cases --------------------------------------------------------------------
bad_cases_dir="$work_dir/bad"
cp -R "$shipped_cases" "$bad_cases_dir"
printf 'lib/shop/discount.js:2\tnot an added line\n' > "$bad_cases_dir/moved-file-new-code/expected.tsv"
run validate "$bad_cases_dir"
expect_eq "validate: an expected line the diff does not add fails" 1 "$last_status"
expect_contains "validate: it names the case and the line" "moved-file-new-code: expected lib/shop/discount.js:2 is not a line review.diff adds" "$last_output"
printf 'lib/shop/discount.js:3\n' > "$bad_cases_dir/moved-file-new-code/expected.tsv"
run validate "$bad_cases_dir"
expect_contains "validate: an expected finding with no class fails" "has no class" "$last_output"
printf 'discount\tnot a location\n' > "$bad_cases_dir/moved-file-new-code/expected.tsv"
run validate "$bad_cases_dir"
expect_contains "validate: a location that is not path:line fails" "is not path:line" "$last_output"
rm "$bad_cases_dir/moved-file-new-code/review.diff"
run validate "$bad_cases_dir"
expect_contains "validate: a case with no diff fails" "moved-file-new-code: no review.diff" "$last_output"
mkdir -p "$work_dir/empty-cases"
run validate "$work_dir/empty-cases"
expect_eq "validate: no cases fails" 1 "$last_status"
run validate "$work_dir/nope"
expect_eq "validate: a missing folder is a usage error" 2 "$last_status"

# --- score -----------------------------------------------------------------------------------------
# A verdict folder where the review found each case's expected finding, at the exact line.
make_verdicts() {
  local folder=$1 case_name location case_dir
  rm -rf "$folder"
  for case_dir in "$shipped_cases"/*/; do
    case_name=$(basename "$case_dir")
    mkdir -p "$folder/$case_name"
    location=$(cut -f1 "$shipped_cases/$case_name/expected.tsv" | head -n 1)
    printf 'TOPIC: correctness\nSTATUS: FAIL\nBOXES:\n- [FAIL] §B1: %s a finding here\nFINDINGS:\n- %s a finding here\n' "$location" "$location" > "$folder/$case_name/correctness.txt"
  done
}
verdicts="$work_dir/verdicts"
make_verdicts "$verdicts"
run score "$shipped_cases" "$verdicts"
expect_eq "score: every expected finding named is full recall" 0 "$last_status"
expect_contains "score: it prints recall" "recall: 5/5 (100.0%)" "$last_output"
expect_not_contains "score: and no misses" "miss	" "$last_output"
expect_contains "score: a line per case" "cast-silences-type	1	1" "$last_output"

# A miss: a case with no verdict folder, and one whose findings name another path.
rm -rf "$verdicts/cast-silences-type"
printf 'TOPIC: correctness\nSTATUS: FAIL\nBOXES:\n- [FAIL] §B1: src/other.ts:5 a finding elsewhere\nFINDINGS:\n- src/other.ts:5 a finding elsewhere\n' > "$verdicts/filter-drops-operator/correctness.txt"
run score "$shipped_cases" "$verdicts"
expect_contains "score: two misses, recall 3/5" "recall: 3/5 (60.0%)" "$last_output"
expect_contains "score: a case with no verdict folder misses its finding, with its class" "miss	cast-silences-type	src/api.ts:5	a cast silencing a type instead of typing the boundary" "$last_output"
expect_contains "score: a finding on another path is a miss" "miss	filter-drops-operator	src/report.ts:5" "$last_output"
run score "$shipped_cases" "$verdicts" --min 70
expect_eq "score: --min fails under the percent" 1 "$last_status"
run score "$shipped_cases" "$verdicts" --min 60
expect_eq "score: --min passes at the percent" 0 "$last_status"

# The window: within 3 lines matches, 5 away does not, and --window widens it.
make_verdicts "$verdicts"
printf 'TOPIC: correctness\nSTATUS: FAIL\nBOXES:\n- [FAIL] §B1: x\nFINDINGS:\n- src/report.ts:8 a finding three lines below\n' > "$verdicts/filter-drops-operator/correctness.txt"
run score "$shipped_cases" "$verdicts"
expect_contains "score: a finding 3 lines away matches" "filter-drops-operator	1	1" "$last_output"
printf 'TOPIC: correctness\nSTATUS: FAIL\nBOXES:\n- [FAIL] §B1: x\nFINDINGS:\n- src/report.ts:10 a finding five lines below\n' > "$verdicts/filter-drops-operator/correctness.txt"
run score "$shipped_cases" "$verdicts"
expect_contains "score: a finding 5 lines away is a miss" "filter-drops-operator	1	0" "$last_output"
run score "$shipped_cases" "$verdicts" --window 5
expect_contains "score: --window 5 matches it" "filter-drops-operator	1	1" "$last_output"

# What counts as a finding: not a PASS box, not 'none', but a FAIL box and an L-prefixed location.
printf 'TOPIC: correctness\nSTATUS: PASS\nBOXES:\n- [PASS] §B1: read src/report.ts:5 and found nothing\nFINDINGS:\n- none\n' > "$verdicts/filter-drops-operator/correctness.txt"
run score "$shipped_cases" "$verdicts"
expect_contains "score: a PASS box citing the line is not a finding" "filter-drops-operator	1	0" "$last_output"
printf 'TOPIC: correctness\nSTATUS: FAIL\nBOXES:\n- [FAIL] §B1: src/report.ts:L5 drops pending\nFINDINGS:\n- none\n' > "$verdicts/filter-drops-operator/correctness.txt"
run score "$shipped_cases" "$verdicts"
expect_contains "score: a FAIL box with an L-prefixed line is a finding" "filter-drops-operator	1	1" "$last_output"
printf 'TOPIC: a\nSTATUS: FAIL\nBOXES:\n- [FAIL] §B1: x\nFINDINGS:\n- src/report.ts:5 one\n' > "$verdicts/filter-drops-operator/a.txt"
printf 'TOPIC: b\nSTATUS: PASS\nBOXES:\n- [PASS] §B1: read src/report.ts:5\nFINDINGS:\n- none\n' > "$verdicts/filter-drops-operator/b.txt"
run score "$shipped_cases" "$verdicts"
expect_contains "score: findings from several topic files count, once" "filter-drops-operator	1	1" "$last_output"
run score "$shipped_cases" "$verdicts" --window x
expect_eq "score: a bad --window is a usage error" 2 "$last_status"
run score "$shipped_cases"
expect_eq "score: missing arguments is a usage error" 2 "$last_status"

# --- record and check-record (what CI runs) ----------------------------------------------------------
make_verdicts "$verdicts"
score_file="$work_dir/repo/plugins/kc-reviewer/tests/recall/score.tsv"
repo="$work_dir/repo"
git init -q -b main "$repo"
mkdir -p "$repo/plugins/kc-reviewer/tests/recall"
cp -R "$shipped_cases" "$repo/plugins/kc-reviewer/tests/recall/cases"
cases="$repo/plugins/kc-reviewer/tests/recall/cases"
run check-record "$cases" "$score_file"
expect_eq "check-record: no recorded run yet passes, with a note" 0 "$last_status"
expect_contains "check-record: it says no run is recorded" "no recorded run yet" "$last_output"
run record "$cases" "$verdicts" "$score_file"
expect_contains "record: it says what it wrote" "recorded: $score_file (5/5)" "$last_output"
expect_contains "record: the file holds the recall" "recall=5/5" "$(cat "$score_file")"
expect_contains "record: and a line per case" "single-purpose-prop	1	1" "$(cat "$score_file")"
run check-record "$cases" "$score_file"
expect_eq "check-record: a record of these cases passes" 0 "$last_status"
run check-record "$cases" "$score_file" --verdicts "$verdicts"
expect_eq "check-record: --verdicts recomputes the same score" 0 "$last_status"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
run_git_in "$repo" branch base

# Nothing dropped against the base: passes. The same score at the base ref passes.
run check-record "$cases" "$score_file" --base base
expect_eq "check-record: the same recall as the base passes" 0 "$last_status"

# The score dropped: re-record from a weaker review and compare with the base.
rm -rf "$verdicts/cast-silences-type"
run record "$cases" "$verdicts" "$score_file"
run check-record "$cases" "$score_file" --base base
expect_eq "check-record: a lower recall than the base fails" 1 "$last_status"
expect_contains "check-record: it says the score dropped" "recall dropped from 5/5 at base to 4/5" "$last_output"
make_verdicts "$verdicts"
run record "$cases" "$verdicts" "$score_file"

# A hand-edited score: the record says 5/5 but the verdicts give less.
rm -rf "$verdicts/cast-silences-type"
run check-record "$cases" "$score_file" --verdicts "$verdicts"
expect_eq "check-record: a record the verdicts do not give fails" 1 "$last_status"
expect_contains "check-record: it says what scoring gives" "says recall 5/5, but scoring $verdicts gives 4/5" "$last_output"
make_verdicts "$verdicts"

# A case changed with no new run.
printf 'src/api.ts:4\ta changed class\n' >> "$cases/cast-silences-type/expected.tsv"
run check-record "$cases" "$score_file"
expect_eq "check-record: a changed case with no new run fails" 1 "$last_status"
expect_contains "check-record: it says to run the review again" "the cases changed since the recorded run" "$last_output"
expect_contains "check-record: and that the expected count moved" "cast-silences-type expects 1 findings, the case lists 2" "$last_output"
git -C "$repo" checkout -q -- .

# A case dropped, and a record deleted.
rm -rf "$cases/guard-missing-on-sibling"
run check-record "$cases" "$score_file"
expect_eq "check-record: a case dropped from the cases fails" 1 "$last_status"
expect_contains "check-record: it names the case the record still lists" "records case guard-missing-on-sibling" "$last_output"
git -C "$repo" checkout -q -- .
rm "$score_file"
run check-record "$cases" "$score_file" --base base
expect_eq "check-record: a deleted record fails when the base has one" 1 "$last_status"
expect_contains "check-record: it says the score is gone" "the recorded score at base is gone" "$last_output"
git -C "$repo" checkout -q -- .

# Invalid cases fail the record check too.
printf 'src/api.ts:1\tnot added\n' > "$cases/cast-silences-type/expected.tsv"
run check-record "$cases" "$score_file"
expect_eq "check-record: invalid cases fail" 1 "$last_status"
git -C "$repo" checkout -q -- .

# --- no model, no key --------------------------------------------------------------------------------
expect_eq "the script calls no model and reads no key" 0 "$(grep -ciE 'curl|wget|anthropic|api[_-]?key|claude (-p|plugin)|ANTHROPIC' "$script" || true)"
run help
expect_contains "help prints the usage" "review-recall.sh check-record <cases> <score-file>" "$last_output"
run nonsense
expect_eq "an unknown command is a usage error" 2 "$last_status"

finish

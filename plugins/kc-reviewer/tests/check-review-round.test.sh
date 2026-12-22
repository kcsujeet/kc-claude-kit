#!/usr/bin/env bash
# Tests scripts/check-review-round.sh (code-review §G13): a round closes only when every dispatched report is in,
# each finding cites a line that exists at the reviewed content, and the repo did not change while it was open.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
scripts=$(dirname "$tests_dir")/scripts

repo=$work_dir/shop
git init -q -b main "$repo"
mkdir -p "$repo/src"
printf 'const a = 1\n' > "$repo/src/cart.ts"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
run_git_in "$repo" switch -q -c sale
printf 'const a = 1\nconst total = a\n' > "$repo/src/cart.ts"
other=$work_dir/api
mkdir -p "$other/src"
printf 'one\ntwo\nthree\n' > "$other/src/orders.rb"

round=$work_dir/round-1
open_round() {
  rm -rf "$round"
  (cd "$repo" && bash "$scripts/gather-review.sh" --worktree main --out-dir "$round" > /dev/null)
  mkdir -p "$round/verdicts"
  bash "$scripts/review-lock.sh" start "$round" "$repo" > /dev/null
}
# write_report <name> [<finding line>...]
write_report() {
  local name=$1
  shift
  { printf 'REVIEW: %s\nFINDINGS:\n' "$name"; if [ "$#" -gt 0 ]; then printf '%s\n' "$@"; else echo '- none'; fi; } > "$round/verdicts/$name.txt"
}
write_clean_reports() { write_report bugs-1; write_report bugs-2; write_report rules; }
run_check() { last_status=0; last_output=$(cd "$repo" && bash "$scripts/check-review-round.sh" "$@" 2>&1) || last_status=$?; }
is_locked() { [ -f "$round/review.lock" ] && echo yes || echo no; }

open_round
write_clean_reports
run_check "$round" "$repo"
expect_eq "clean reports close the round" 0 "$last_status"
expect_eq "the lock is lifted" no "$(is_locked)"
expect_eq "the round is recorded" "SOURCE: check-review-round.sh
ROUND: full
REVIEWERS: bugs-1,bugs-2,rules" "$(cat "$round/verdicts/verification.txt")"

open_round
write_report bugs-1
write_report rules
run_check "$round" "$repo"
expect_eq "a dispatched report that is missing is refused" 1 "$last_status"
expect_contains "it names the report" "bugs-2: no report" "$last_output"
expect_eq "the round stays locked" yes "$(is_locked)"

open_round
write_clean_reports
printf 'FINDINGS:\n- none\n' > "$round/verdicts/rules.txt"
printf 'REVIEW: bugs-2\n' > "$round/verdicts/bugs-2.txt"
run_check "$round" "$repo"
expect_contains "a report with no REVIEW: line is refused" "rules: no 'REVIEW: rules' line" "$last_output"
expect_contains "a report with no FINDINGS: line is refused" "bugs-2: no 'FINDINGS:' line" "$last_output"

open_round
write_clean_reports
write_report bugs-1 '- 🔴 src/cart.ts:9 (correctness): nothing there. Fix.' '- 🟠 src/gone.ts:1 (security): no file. Fix.' '- src/cart.ts:1: no severity.' '- 🟡 src/cart.ts (naming): no line.'
run_check "$round" "$repo"
expect_eq "a finding that cites nothing real is refused" 1 "$last_status"
expect_contains "a line past the end" "bugs-1: src/cart.ts:9 is not in the reviewed content" "$last_output"
expect_contains "a file that is not there" "bugs-1: src/gone.ts:1 is not in the reviewed content" "$last_output"
expect_contains "a finding with no severity" "not a finding line: - src/cart.ts:1" "$last_output"
expect_contains "a finding with no line" "not a finding line: - 🟡 src/cart.ts (naming)" "$last_output"

open_round
write_clean_reports
# shellcheck disable=SC2016 # the backticks are literal Markdown
write_report bugs-1 '- 🔴 `src/cart.ts:L2` (correctness): the sum is wrong. Fix.' '- 🟠 src/orders.rb:3 (security): the other repo. Fix.'
run_check "$round" "$repo"
expect_contains "a line in another repo is unknown without its root" "src/orders.rb:3 is not in the reviewed content" "$last_output"
run_check "$round" "$repo" "$other"
expect_eq "another root the change spans resolves it" 0 "$last_status"

# A reviewer that cites the file by its full path is not asked again: the saved report gets the path inside the repo.
open_round
write_clean_reports
write_report bugs-1 "- 🔴 $repo/src/cart.ts:2 (correctness): differs from $repo/src/cart.ts:1. Fix." "- 🟠 $other/src/orders.rb:3 (security): the other repo. Fix."
printf 'REVIEW: skeptic\nFINDINGS:\n- 🟡 %s/src/cart.ts:1 (skeptic): reuse it.\n' "$(cd "$repo" && pwd -P)" > "$round/skeptic.txt"
run_check "$round" "$repo" "$other"
expect_eq "full paths inside the repos close the round" 0 "$last_status"
expect_eq "the saved report cites paths inside the repo" '- 🔴 src/cart.ts:2 (correctness): differs from src/cart.ts:1. Fix.
- 🟠 api/src/orders.rb:3 (security): the other repo. Fix.' "$(grep '^- ' "$round/verdicts/bugs-1.txt")"
expect_contains "and so does the skeptic's" "- 🟡 src/cart.ts:1 (skeptic)" "$(cat "$round/skeptic.txt")"

open_round
write_clean_reports
write_report bugs-1 '- 🔴 src/cart.ts:2 (correctness): a/b is wrong. Fix.'
run_check "$round" "$repo" "$work_dir/no-such-repo"
expect_eq "a root that is not there leaves the report as it is" "- 🔴 src/cart.ts:2 (correctness): a/b is wrong. Fix." "$(grep '^- ' "$round/verdicts/bugs-1.txt")"

open_round
write_clean_reports
write_report bugs-1 "- 🔴 $repo/src/cart.ts:9 (correctness): past the end. Fix." "- 🔴 $repo-old/src/cart.ts:1 (correctness): another checkout. Fix."
run_check "$round" .
expect_eq "full paths that lead nowhere do not close the round" 1 "$last_status"
expect_contains "a full path to a line that is not there is still refused" "bugs-1: src/cart.ts:9 is not in the reviewed content" "$last_output"
expect_contains "a checkout whose name only starts the same is another repo" "bugs-1: $repo-old/src/cart.ts:1 is not in the reviewed content" "$last_output"

open_round
write_clean_reports
write_report bugs-1 '* 🔴 src/cart.ts:1 (correctness): a star. Fix.' '1. 🟠 src/cart.ts:1 (correctness): numbered. Fix.' '  - 🟡 src/cart.ts:1 (naming): indented. Fix.' 'some loose words'
run_check "$round" "$repo"
expect_contains "a finding bulleted with a star" "not a finding line: * 🔴" "$last_output"
expect_contains "a numbered finding" "not a finding line: 1. 🟠" "$last_output"
expect_contains "an indented finding" "not a finding line:   - 🟡" "$last_output"
expect_contains "a loose line in the list" "not a finding line: some loose words" "$last_output"

open_round
write_clean_reports
write_report bugs-1 '- 🔴 src/cart.ts:2 (correctness): the sum is wrong.' '  Use the sale.' '' 'That is all I found.'
run_check "$round" "$repo"
expect_eq "a continuation and a closing remark are allowed" 0 "$last_status"

open_round
write_clean_reports
write_report bugs-1 '- none' '' '* 🔴 src/cart.ts:1 after a blank line'
run_check "$round" "$repo"
expect_contains "a marked line after the list still counts" "not a finding line: * 🔴" "$last_output"

open_round
write_clean_reports
printf 'REVIEW: skeptic\nFINDINGS:\n- 🔴 src/cart.ts:9 (skeptic): delete it.\n* 🟠 src/cart.ts:1 starred\n' > "$round/skeptic.txt"
run_check "$round" "$repo"
expect_contains "the skeptic's lines are checked for a real place" "skeptic: src/cart.ts:9 is not in the reviewed content" "$last_output"
expect_contains "and for the shape" "skeptic: not a finding line: * 🟠" "$last_output"

open_round
write_clean_reports
write_report bugs-1 '- 🔴 src/cart.ts:0 (correctness): line zero. Fix.'
run_check "$round" "$repo"
expect_contains "a finding at line 0 is refused" "bugs-1: src/cart.ts:0 is not in the reviewed content" "$last_output"
write_report bugs-1 '- 🔴 src/nowhere.ts:1 (correctness): neither root has it. Fix.'
run_check "$round" "$repo" "$other"
expect_contains "a file no root has is refused" "bugs-1: src/nowhere.ts:1 is not in the reviewed content" "$last_output"
expect_not_contains "with no shell error" "No such file" "$last_output"

open_round
write_clean_reports
grep -vE '^(TREE|HEAD_SHA)=' "$round/meta.env" > "$round/meta.cut"
mv "$round/meta.cut" "$round/meta.env"
run_check "$round" "$repo"
expect_eq "a round that names no content is a usage error" 2 "$last_status"
expect_contains "it says so" "meta.env names no TREE or HEAD_SHA" "$last_output"

open_round
write_clean_reports
rm "$round/review.lock"
run_check "$round" "$repo"
expect_eq "a round with no lock closes" 0 "$last_status"

open_round
write_report bugs-1
run_check --bugs "$round" "$repo"
expect_eq "a bug round asks for one report" 0 "$last_status"
expect_contains "and says which it was" "ROUND: bugs" "$(cat "$round/verdicts/verification.txt")"

open_round
write_clean_reports
printf 'const b = 2\n' >> "$repo/src/cart.ts"
run_check "$round" "$repo"
expect_eq "a repo edited while the round is open is refused" 1 "$last_status"
expect_contains "it names the file" "src/cart.ts" "$last_output"
expect_eq "no verification record is written" no "$([ -f "$round/verdicts/verification.txt" ] && echo yes || echo no)"

finish

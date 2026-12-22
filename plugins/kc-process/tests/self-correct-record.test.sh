#!/usr/bin/env bash
# Tests scripts/self-correct-record.sh: the record is keyed on the content's tree hash (never a commit), is
# refused for a round that is not closed or a review that is due, and the review closes (clean=yes, exit 0) only
# when every finding is fixed, dropped with a reason, moved to named work or decided by the person; a later commit
# of the same content still finds it, changed content does not. What needs a review is next-review.test.sh's.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
reviewer_scripts="$(dirname "$tests_dir")/../kc-reviewer/scripts"
export KC_SELF_CORRECT_DIR="$work_dir/records"

repo="$work_dir/repo"
git init -q -b main "$repo"
printf 'one\n' > "$repo/a.txt"
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m base
printf 'two\n' >> "$repo/a.txt"
printf 'new\n' > "$repo/b.txt"
tree=$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")

# Builds pass folder <name>: one closed full round whose rules report lists <findings> findings (0 or 1).
make_pass() {
  local name=$1 findings=$2 report
  pass="$work_dir/$name"
  rm -rf "$KC_SELF_CORRECT_DIR" "$pass"
  mkdir -p "$pass/round-1/verdicts"
  for report in bugs-1 bugs-2 rules; do printf 'REVIEW: %s\nFINDINGS:\n' "$report" > "$pass/round-1/verdicts/$report.txt"; done
  printf 'HEAD_SHA=%s\nTREE=%s\n' "$(git -C "$repo" rev-parse HEAD)" "$tree" > "$pass/round-1/meta.env"
  printf 'SOURCE: check-review-round.sh\nROUND: full\n' > "$pass/round-1/verdicts/verification.txt"
  [ "$findings" -eq 0 ] || add_finding b.txt:1 "a finding"
}
# add_finding <path:line> <text> [<report>]
add_finding() { printf -- '- 🟡 %s: %s\n' "$1" "$2" >> "$pass/round-1/verdicts/${3:-rules}.txt"; }
# Writes the one line of <file> that settles make_pass's finding; $2 is "status|detail".
write_settlement() { printf '%s\tb.txt:1 a finding\t%s\n' "${2%%|*}" "${2#*|}" > "$1"; }
write_record() { (cd "$repo" && bash "$scripts/self-correct-record.sh" write "$@" 2>&1); }
record_status() { (cd "$repo" && bash "$scripts/self-correct-record.sh" "$@" > /dev/null 2>&1) && echo yes || echo no; }

make_pass unclosed 0
rm "$pass/round-1/verdicts/verification.txt"
expect_contains "a round that is not closed is refused" "round-1: not closed: run check-review-round.sh" "$(write_record --open 0 --size full --pass "$pass")"
make_pass clean 0
output=$(write_record --open 0 --size full --pass "$pass") && closed=yes || closed=no
expect_eq "a review that found nothing is recorded" yes "$closed"
expect_contains "it says clean" "clean=yes" "$output"
expect_not_contains "with nothing dropped or moved it lists nothing" "Not fixed" "$output"
expect_eq "it is keyed on the working tree's content" yes "$([ -f "$KC_SELF_CORRECT_DIR/$tree" ] && echo yes || echo no)"
record=$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$tree")
expect_contains "the record names the tree" "tree=$tree" "$record"
expect_contains "and the pass folder and size" "size=full" "$record"
expect_contains "and what was reviewed" "full=$tree" "$record"
expect_eq "check --clean passes for a clean record" yes "$(record_status check "$tree" --clean)"

# Committing the same content, then amending it, keeps the tree and so the record.
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m work
run_git_in "$repo" commit -q --amend -m "work, reworded"
expect_eq "the commit's tree is the recorded content" "$tree" "$(git -C "$repo" rev-parse 'HEAD^{tree}')"
expect_eq "a record made before the commit is found for it" yes "$(record_status check "$(git -C "$repo" rev-parse 'HEAD^{tree}')")"
printf 'three\n' >> "$repo/a.txt"
expect_eq "changed content has no record" no "$(record_status check "$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")")"
git -C "$repo" checkout -q a.txt

make_pass findings 1
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a finding no line settles does not close" no "$closed"
expect_contains "its record is not clean" "clean=no" "$output"
expect_contains "it names the finding and says to settle it" "The review is not closed. Settle each of these" "$output"
expect_contains "the record keeps the unsettled finding, for the QA refusal" "unsettled=b.txt:1 a finding" "$(cat "$KC_SELF_CORRECT_DIR/$tree")"
expect_eq "check --clean refuses an unclean record" no "$(record_status check "$tree" --clean)"
output=$(write_record --open 1 --pass "$pass") && closed=yes || closed=no
expect_eq "an open finding without fixes.txt is refused" no "$closed"
expect_contains "it asks for fixes.txt" "no fixes.txt" "$output"
readonly QUESTION='checked: the ticket and the history say nothing about it; pick: keep the old wording'
printf 'open\tb.txt:1 a finding\t%s\n' "$QUESTION" > "$pass/fixes.txt"
output=$(write_record --open 1 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a question waiting for the person keeps the review open" no "$closed"
expect_contains "it shows what was checked and the pick" "b.txt:1 a finding ($QUESTION)" "$output"
expect_eq "it is listed once, not again as unsettled" 1 "$(grep -c '^unsettled=' "$KC_SELF_CORRECT_DIR/$tree")"
# The same finding settled each way a review may settle it without a fix; none needs the person to allow a step.
for settlement in 'dismissed|fails safe: it only refuses an empty name' 'dismissed|pre-existing: the base prints the same line' 'dismissed|not so: line 1 already checks it' 'moved|ABC-12, the export page' 'moved|pull request #40' 'moved|https://tracker.example/7' 'asked|keep the old wording'; do
  write_settlement "$pass/fixes.txt" "$settlement"
  output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 settled, the review closes: $settlement" yes "$closed"
done
for settlement in 'dismissed|pre-existing' 'dismissed|fails safe: ok' 'moved|later' 'moved|' 'asked|'; do
  write_settlement "$pass/fixes.txt" "$settlement"
  output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a settlement that does not say why or where is refused: $settlement" no "$closed"
done
add_finding a.txt:1 "an old problem"
add_finding a.txt:9 "a strict guard"
printf 'asked\tb.txt:1 a finding\tkeep it\nmoved\ta.txt:1 an old problem\tABC-12\ndismissed\ta.txt:L9 a strict guard\tfails safe: it only refuses an empty name\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 each finding settled, an L-prefixed line included" yes "$closed"
expect_contains "the close lists what was dropped, with its reason" "dismissed: a.txt:L9 a strict guard (fails safe: it only refuses an empty name)" "$output"
expect_contains "and what was moved, with where" "moved: a.txt:1 an old problem (ABC-12)" "$output"

# Both bug reviewers on one line are one finding; the skeptic's findings are settled like any other.
make_pass both-found 0
add_finding b.txt:1 "the total is wrong" bugs-1
add_finding b.txt:1 "the tax is added twice" bugs-2
printf 'REVIEW: skeptic\nFINDINGS:\n- 🟠 a.txt:1 (skeptic): delete: unused.\n' > "$pass/round-1/skeptic.txt"
output=$(write_record --open 0 --pass "$pass") || true
expect_contains "two problems both bug reviewers put on one line stay, as one item" "  b.txt:1 the total is wrong Also: the tax is added twice" "$output"
printf 'dismissed\tb.txt:1\tfails safe: it only refuses an empty name\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "one line settles what both bug reviewers found" 1 "$(grep -c '^unsettled=' "$KC_SELF_CORRECT_DIR/$tree")"
expect_contains "the skeptic's finding is left" "unsettled=a.txt:1 (skeptic)" "$(cat "$KC_SELF_CORRECT_DIR/$tree")"

# An unsettled finding outlives its pass folder: the branch's record still holds it.
make_pass carried 1
run_git_in "$repo" switch -q -c carried
write_record --open 0 --pass "$pass" > /dev/null || true
mkdir -p "$work_dir/carried-later"
output=$(write_record --open 0 --pass "$work_dir/carried-later") && closed=yes || closed=no
expect_eq "§SC3 a new empty pass folder does not forget an unsettled finding" no "$closed"
expect_contains "it names it" "  b.txt:1 a finding" "$output"
printf 'dismissed\tb.txt:1 a finding\tfails safe: it only refuses an empty name\n' > "$work_dir/carried-later/fixes.txt"
output=$(write_record --open 0 --pass "$work_dir/carried-later") && closed=yes || closed=no
expect_eq "§SC3 a line that settles it closes the review" yes "$closed"
run_git_in "$repo" switch -q main
run_git_in "$repo" branch -q -D carried

# Two findings on one line: settling one never settles the other, whether the line quotes it or gives only the place.
make_pass same-line 1
add_finding b.txt:1 "the total is wrong"
for named in 'b.txt:1 a finding' 'b.txt:1' 'b.txt:1 reworded'; do
  printf 'dismissed\t%s\tfails safe: it only refuses an empty name\n' "$named" > "$pass/fixes.txt"
  output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a second finding on the same line keeps the review open: $named" no "$closed"
  expect_contains "it is named" "  b.txt:1 the total is wrong" "$output"
done
# A location matches by its trailing path parts; a different file of the same name, or another line, settles nothing.
make_pass short_path 0
add_finding src/shop/b.txt:1 "a finding"
for named in 'b.txt:1' './src/shop/b.txt:1' 'shop/b.txt:1'; do
  printf 'moved\t%s reworded\tABC-12\n' "$named" > "$pass/fixes.txt"
  output=$(write_record --open 0 --pass "$pass") || true
  expect_contains "a line at $named settles the finding at src/shop/b.txt:1" "(clean=yes)" "$output"
done
for named in 'b.txt:2' 'ab.txt:1' 'other/b.txt:1'; do
  printf 'moved\t%s reworded\tABC-12\n' "$named" > "$pass/fixes.txt"
  output=$(write_record --open 0 --pass "$pass") || true
  expect_contains "a line at $named leaves the finding at src/shop/b.txt:1 open" "(clean=no)" "$output"
done

make_pass fixes-shape 1
printf 'dismissed\tb.txt:1 a finding\tnot worth it\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a dismissal whose reason cites no rule or convention is refused" no "$closed"
expect_contains "it asks for the rule" "cites the rule or convention it rests on" "$output"
printf 'dismissed\tb.txt:1 a finding\tsimplicity §P6: the guard is the named intermediate it allows\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a dismissal citing a box id is settled and recorded" yes "$closed"
printf 'dismissed\tb.txt:1 a finding\tthe repo settled it as R2 in .claude/review-conventions.md\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a dismissal citing a repo convention is recorded" yes "$closed"
# The plan or the scope says what was agreed, never whether the finding is wrong.
for reason in '§SH1: the approved plan keeps the old total' '§G2: outside this ticket' 'simplicity §P6: outside the approved paths' 'not so: outside the approved paths of the plan' 'Out of scope for this pull request, see R2' 'fails safe: it is not part of the task' 'not so: §SH1 the plan keeps the old total' 'fails safe: §SH1 the plan keeps the old total' 'pre-existing: §SH1 the plan keeps the old total' '§SH1: keeps the old total' '§G2: the old total stays' 'simplicity §P6: beyond the agreed scope' 'the approved plan keeps it, R2' '§P6: out of scope' 'not so: out of scope' 'simplicity §P6: not in scope' 'clarity §C5: beyond scope' '§P6: outside scope'; do
  write_settlement "$pass/fixes.txt" "dismissed|$reason"
  output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a dismissal resting on the plan or scope is refused: $reason" no "$closed"
  expect_contains "it says what to do instead" "Fix it, move it to a named ticket or pull request, or ask the person" "$output"
done
for settlement in 'dismissed|pre-existing: the base prints the same line, and it is outside this ticket' 'dismissed|not so: the order in scope here is the saved one' 'dismissed|simplicity §P6 allows it, and §SH4 compared both' 'dismissed|§P6: the file is outside the path this guard reads' 'dismissed|clarity §C5: the name is not in scope in that function' 'dismissed|not so: §P6 the check is not in the printed output' 'dismissed|§P6: the check is not in the printed output' 'asked|the approved plan keeps it'; do
  write_settlement "$pass/fixes.txt" "$settlement"
  output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a reason that answers the finding still settles it: $settlement" yes "$closed"
done
for reason in 'later' 'fails safe' 'needs a decision' 'pre-existing' 'checked: ; pick: keep it' 'checked: the ticket' 'checked: the ticket; pick:'; do
  printf 'open\tb.txt:1 a finding\t%s\n' "$reason" > "$pass/fixes.txt"
  output=$(write_record --open 1 --pass "$pass") || true
  expect_contains "§SC3 an open line that does not say what was checked and the pick is refused: $reason" "One you can settle is fixed, dismissed or moved instead" "$output"
done
printf 'open\tb.txt:1 a finding\t%s\n' "$QUESTION" > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 open lines that do not number --open are refused" no "$closed"
expect_contains "it gives both counts" "fixes.txt has 1 open line(s), --open says 0" "$output"
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC4 a fixed line that names no test file is refused" no "$closed"
expect_contains "it says so" "b.txt is not a test file" "$output"
printf 'fixed\tb.txt:1 a finding\ttests/b.test.sh\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC4 a fixed line whose test the fixes did not change is refused" no "$closed"
expect_contains "it names the test" "don't add or change tests/b.test.sh" "$output"
mkdir -p "$repo/tests"
printf 'test\n' > "$repo/tests/b.test.sh"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC4 a fix with its changed test is recorded with no further round" yes "$closed"
rm -rf "$repo/tests"
printf 'skipped\tb.txt:1 a finding\n' > "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "an unknown status is refused" no "$closed"
expect_contains "it lists the statuses" "is not fixed, mechanical, dismissed, moved, asked or open" "$output"

output=$(write_record --open x --pass "$pass") && closed=yes || closed=no
expect_eq "--open must be a count" no "$closed"
expect_eq "check with no record for a tree" no "$(record_status check "$(printf 'a%.0s' {1..40})")"
expect_eq "check needs a tree hash" no "$(record_status check not-a-hash)"
expect_contains "help prints the usage" "self-correct-record.sh write" "$(bash "$scripts/self-correct-record.sh" help)"

# --- the edits reach past the reviewed change: recorded and named, never held ------------------------
make_pass scope 1
printf 'b.txt\n' > "$pass/round-1/changed-files.txt"
printf -- '--- /dev/null\n+++ b/b.txt\n@@ -0,0 +1 @@\n+new\n' > "$pass/round-1/review.diff"
printf 'mechanical\tb.txt:1 a finding\tb.txt\n' > "$pass/fixes.txt"
printf 'edited\n' >> "$repo/a.txt"
printf 'mechanical\ta rename\ta.txt\n' >> "$pass/fixes.txt"
output=$(write_record --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "scope: an edit to a file outside round 1 is recorded without the person's words" yes "$closed"
expect_contains "scope: the close names it for the merge" $'Reached past the reviewed change; name these when you ask for the merge:\n  outside round 1: a.txt' "$output"
expect_contains "scope: and the record keeps it" "widened=outside round 1: a.txt" "$(cat "$KC_SELF_CORRECT_DIR/$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")")"
git -C "$repo" checkout -q a.txt

finish

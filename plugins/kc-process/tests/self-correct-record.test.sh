#!/usr/bin/env bash
# Tests scripts/self-correct-record.sh: the record is keyed on the content's tree hash (never a
# commit), is refused without verdict blocks, without fixes.txt after round 1 or with an open finding,
# and when the last round read other content; the review closes (clean=yes, exit 0) only when every finding is
# fixed, dropped with a reason, moved to named work or decided by the person; a later commit of the same content still finds it, changed content does not.
# §SC7: a later round is judged by someone other than the writer of its fixes; --rounds-limited settles the content.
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

# Builds pass folder <name> with <rounds> rounds, each with one topic block listing <findings> findings.
make_pass() {
  local name=$1 rounds=$2 findings=$3 round
  pass="$work_dir/$name"
  for ((round = 1; round <= rounds; round++)); do
    mkdir -p "$pass/round-$round/verdicts"
    printf 'REVIEWER: reviewer-%s\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' "$round" > "$pass/round-$round/verdicts/naming.txt"
    printf 'HEAD_SHA=%s\nTREE=%s\n' "$(git -C "$repo" rev-parse HEAD)" "$tree" > "$pass/round-$round/meta.env"
    printf 'SOURCE: verify-topic-blocks.sh\n' > "$pass/round-$round/verdicts/verification.txt"
    if [ "$round" -gt 1 ]; then : > "$pass/round-$round/uses.txt"; : > "$pass/round-$round/uses-verdicts.txt"; fi
  done
  if [ "$findings" -gt 0 ]; then
    printf -- '- b.txt:1 a finding\n' >> "$pass/round-$rounds/verdicts/naming.txt"
  fi
}
# Appends to fixes.txt the writer line of each round after the first: the agent that wrote the fixes it reviews.
add_writers() { local round; for ((round = 2; round <= $2; round++)); do printf 'writer\t%s\twriter-%s\n' "$round" "$round" >> "$1/fixes.txt"; done; }
# Writes the one line of <file> that settles make_pass's finding; $2 is "status|detail".
write_settlement() { printf '%s\tb.txt:1 a finding\t%s\n' "${2%%|*}" "${2#*|}" > "$1"; }
write_record() { (cd "$repo" && bash "$scripts/self-correct-record.sh" write "$@" 2>&1); }
record_status() { (cd "$repo" && bash "$scripts/self-correct-record.sh" "$@" > /dev/null 2>&1) && echo yes || echo no; }

make_pass unverified 1 0
rm "$pass/round-1/verdicts/verification.txt"
expect_contains "a round with no verifier output is refused" "no verdicts/verification.txt from verify-topic-blocks.sh" "$(write_record --rounds 1 --open 0 --size full --pass "$pass")"
make_pass clean 1 0
output=$(write_record --rounds 1 --open 0 --size full --pass "$pass") && closed=yes || closed=no
expect_eq "a pass that found nothing is recorded" yes "$closed"
expect_contains "it says clean" "clean=yes" "$output"
expect_not_contains "with nothing dropped or moved it lists nothing" "Not fixed" "$output"
expect_eq "it is keyed on the working tree's content" yes "$([ -f "$KC_SELF_CORRECT_DIR/$tree" ] && echo yes || echo no)"
expect_contains "the record names the tree" "tree=$tree" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$tree")"
expect_contains "and the pass folder and size" "size=full" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$tree")"
expect_eq "check --clean passes for a clean record" yes "$(record_status check "$tree" --clean)"

# Committing the same content, then amending it, keeps the tree and so the record.
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m work
run_git_in "$repo" commit -q --amend -m "work, reworded"
expect_eq "the commit's tree is the recorded content" "$tree" "$(git -C "$repo" rev-parse 'HEAD^{tree}')"
expect_eq "a record made before the commit is found for it" yes "$(record_status check "$(git -C "$repo" rev-parse 'HEAD^{tree}')")"

printf 'three\n' >> "$repo/a.txt"
changed_tree=$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")
expect_eq "changed content has no record" no "$(record_status check "$changed_tree")"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "content that changed after the last round is refused" no "$closed"
expect_contains "it says the delta needs a round" "review the delta" "$output"
git -C "$repo" checkout -q a.txt

make_pass findings 1 1
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a last round with a finding no line settles does not close" no "$closed"
expect_contains "its record is not clean" "clean=no" "$output"
expect_contains "it names the finding and says to settle it" "The review is not closed. Settle each of these" "$output"
expect_contains "the record keeps the unsettled finding, for the walk's refusal" "unsettled=b.txt:1 a finding" "$(cat "$KC_SELF_CORRECT_DIR/$tree")"
expect_eq "check --clean refuses an unclean record" no "$(record_status check "$tree" --clean)"
output=$(write_record --rounds 1 --open 1 --pass "$pass") && closed=yes || closed=no
expect_eq "an open finding without fixes.txt is refused" no "$closed"
expect_contains "it asks for fixes.txt" "fixes.txt" "$output"
readonly QUESTION='checked: the ticket and the history say nothing about it; pick: keep the old wording'
printf 'open\tb.txt:1 a finding\t%s\n' "$QUESTION" > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 1 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a question waiting for the person keeps the review open" no "$closed"
expect_contains "an open finding is never clean" "clean=no" "$output"
expect_contains "it shows what was checked and the pick" "b.txt:1 a finding ($QUESTION)" "$output"
expect_eq "it is listed once, not again as unsettled" 1 "$(grep -c '^unsettled=' "$KC_SELF_CORRECT_DIR/$tree")"
# The same finding settled each way a review may settle it without a fix; none needs the person to allow a step.
for settlement in 'dismissed|fails safe: it only refuses an empty name' 'dismissed|pre-existing: the base prints the same line' 'dismissed|not so: line 1 already checks it' 'moved|ABC-12, the export page' 'moved|pull request #40' 'moved|https://tracker.example/7' 'asked|keep the old wording'; do
  write_settlement "$pass/fixes.txt" "$settlement"
  output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 settled, the review closes: $settlement" yes "$closed"
done
for settlement in 'dismissed|pre-existing' 'dismissed|fails safe: ok' 'moved|later' 'moved|' 'asked|'; do
  write_settlement "$pass/fixes.txt" "$settlement"
  output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a settlement that does not say why or where is refused: $settlement" no "$closed"
done
# A review that ends with one old problem moved, one dropped and one question: only the question is named.
printf -- '- a.txt:1 an old problem\n- a.txt:9 a strict guard\n' >> "$pass/round-1/verdicts/naming.txt"
printf 'open\tb.txt:1 a finding\t%s\nmoved\ta.txt:1 an old problem\tABC-12\ndismissed\ta.txt:9 a strict guard\tfails safe: it only refuses an empty name\n' "$QUESTION" > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 1 --pass "$pass") || true
expect_contains "§SC3 only the question is unsettled" "unsettled=b.txt:1" "$(grep '^unsettled=' "$KC_SELF_CORRECT_DIR/$tree")"
expect_not_contains "the moved and dropped ones are not" "a.txt" "$(grep '^unsettled=' "$KC_SELF_CORRECT_DIR/$tree")"
printf 'asked\tb.txt:1 a finding\tkeep it\nmoved\ta.txt:1 an old problem\tABC-12\ndismissed\ta.txt:9 a strict guard\tfails safe: it only refuses an empty name\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 with the question answered the review closes" yes "$closed"
expect_contains "the close lists what was dropped, with its reason" "dismissed: a.txt:9 a strict guard (fails safe: it only refuses an empty name)" "$output"
expect_contains "and what was moved, with where" "moved: a.txt:1 an old problem (ABC-12)" "$output"

make_pass two-rounds 2 0
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "rounds after the first need fixes.txt" no "$closed"
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "a later round with no writer line in fixes.txt is refused" no "$closed"
expect_contains "it names the missing writer line" "fixes.txt has no line 'writer<TAB>2<TAB><id>'" "$output"
add_writers "$pass" 2
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "two rounds and fixes.txt are recorded" yes "$closed"
expect_contains "the last round found nothing: clean" "clean=yes" "$output"
# A fresh judge: the agent that wrote round 2's fixes does not grade them.
printf 'REVIEWER: writer-2\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' > "$pass/round-2/verdicts/naming.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "a round graded by the agent that wrote its fixes is refused" no "$closed"
expect_contains "it says to dispatch a fresh reviewer" "graded by writer-2, the agent that wrote this round's fixes: dispatch a fresh reviewer" "$output"
printf 'TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' > "$pass/round-2/verdicts/naming.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "a later round's verdict file with no REVIEWER stamp is refused" no "$closed"
expect_contains "it names the file" "naming.txt has no 'REVIEWER: <dispatch id>' line" "$output"
printf 'REVIEWER: reviewer-2\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' > "$pass/round-2/verdicts/naming.txt"
printf '1 fixes re-checked\n' > "$pass/round-2/verdicts/checklist.txt"
printf 'SOURCE: verify-topic-blocks.sh\nTOPIC: verification\nSTATUS: PASS\n' > "$pass/round-2/verdicts/verification.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "a round graded by a fresh reviewer is written, and the session's own checklist and verification files need no stamp" yes "$closed"
rm -f "$KC_SELF_CORRECT_DIR/$tree"

make_pass with-scope 1 0
printf -- '- 3 rewrites checked against naming\n' >> "$pass/round-1/verdicts/naming.txt"
printf 'SCOPE:\n- [PASS] §G1: one PR\n- [N/A] §G4: read whole\n' > "$pass/round-1/verdicts/scope.txt"
output=$(write_record --rounds 1 --open 0 --size full --pass "$pass")
expect_contains "a reviewer's count of rewrites and a SCOPE: block's boxes in the next file are not findings: clean" "clean=yes" "$output"

make_pass broken-use 2 0
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
add_writers "$pass" 2
printf '  b.txt:3: use\n' > "$pass/round-2/uses.txt"
printf '  b.txt:3: use\tbreaks\tline 3 reads the old name\n' > "$pass/round-2/uses-verdicts.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "a use marked breaks keeps the review open" no "$closed"
expect_contains "it names the use" "  b.txt:3: use" "$output"
# final.txt is for after the last round: with a round left, its fixed line settles nothing.
make_pass early-final 1 1
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "a final.txt line written while a round is left does not close the review" no "$closed"
# Round 2 settles in final.txt: a round 1 line of fixes.txt never settles what round 2 found.
make_pass second-round 2 1
printf 'dismissed\tb.txt:1 a finding\tfails safe: it only refuses an empty name\n' > "$pass/fixes.txt"
add_writers "$pass" 2
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 round 2's finding needs its own line in final.txt" no "$closed"
printf 'moved\tb.txt:1 a finding\tlater\n' > "$pass/final.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") || true
expect_contains "§SC3 final.txt lines are checked too" "final.txt line 1: a moved finding names the work that has it" "$output"
for settlement in 'moved|ABC-12' 'dismissed|fails safe: it only refuses an empty name' 'asked|keep it'; do
  write_settlement "$pass/final.txt" "$settlement"
  output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 settled in final.txt, the review closes: $settlement" yes "$closed"
  [ "${settlement%%|*}" = asked ] || expect_eq "and is shown once with the diff" 1 "$(grep -cF "${settlement%%|*}: b.txt:1 a finding (${settlement#*|})" <<< "$output")"
done
rm "$pass/final.txt"
printf 'open\tb.txt:1 a finding\t%s\n' "$QUESTION" > "$pass/fixes.txt"
add_writers "$pass" 2
output=$(write_record --rounds 2 --open 1 --pass "$pass") || true
expect_eq "§SC3 a question left by round 2 is listed once" 1 "$(grep -c '^unsettled=' "$KC_SELF_CORRECT_DIR/$tree")"

# Two findings on one line: settling one never settles the other, whether the line quotes it or gives only the place.
make_pass same-line 1 1
printf -- '- b.txt:1 the total is wrong\n' >> "$pass/round-1/verdicts/naming.txt"
for named in 'b.txt:1 a finding' 'b.txt:1' 'b.txt:1 reworded'; do
  printf 'dismissed\t%s\tfails safe: it only refuses an empty name\n' "$named" > "$pass/fixes.txt"
  output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a second finding on the same line keeps the review open: $named" no "$closed"
  expect_contains "it is named" "  b.txt:1 the total is wrong" "$output"
done
make_pass reworded 1 1
printf 'moved\tb.txt:1 reworded\tABC-12\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "a reworded line settles the only finding at its place" yes "$closed"
printf 'fixed\t\tb.txt\n' > "$pass/final.txt"
printf 'mechanical\tc.txt:1 rename\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --rounds-limited "stop at 1" --pass "$pass") && closed=yes || closed=no
expect_eq "a final.txt line with no finding settles nothing" no "$closed"
# A round 1 finding left out of fixes.txt is named at the close, even when round 2 found nothing.
make_pass first-round-left 2 0
printf -- '- a.txt:1 an old problem\n' >> "$pass/round-1/verdicts/naming.txt"
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
add_writers "$pass" 2
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a round 1 finding with no line keeps the review open" no "$closed"
expect_contains "it is named" "  a.txt:1 an old problem" "$output"
printf 'mechanical\ta.txt:1 an old problem\n' >> "$pass/fixes.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 with its line the review closes" yes "$closed"

# fixes.txt is checked at the round close (L, T): each line's shape, a fix's test, an open line's reason,
# and a dismissal that cites the rule or convention it rests on (§SC3).
make_pass fixes-shape 1 1
printf 'dismissed\tb.txt:1 a finding\tnot worth it\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a dismissal whose reason cites no rule or convention is refused" no "$closed"
expect_contains "it asks for the rule" "cites the rule or convention it rests on" "$output"
printf 'dismissed\tb.txt:1 a finding\tsimplicity §P6: the guard is the named intermediate it allows\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a dismissal citing a box id is settled and recorded" yes "$closed"
printf 'dismissed\tb.txt:1 a finding\tthe repo settled it as R2 in .claude/review-conventions.md\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 a dismissal citing a repo convention is recorded" yes "$closed"
# The plan or the scope says what was agreed, never whether the finding is wrong.
for reason in '§SH1: the approved plan keeps the old total' '§G2: outside this ticket' 'simplicity §P6: outside the approved paths' 'not so: outside the approved paths of the plan' 'Out of scope for this pull request, see R2' 'fails safe: it is not part of the task' 'not so: §SH1 the plan keeps the old total' 'fails safe: §SH1 the plan keeps the old total' 'pre-existing: §SH1 the plan keeps the old total' '§SH1: keeps the old total' '§G2: the old total stays' 'simplicity §P6: beyond the agreed scope' 'the approved plan keeps it, R2' '§P6: out of scope' 'not so: out of scope' 'simplicity §P6: not in scope' 'clarity §C5: beyond scope' '§P6: outside scope'; do
  write_settlement "$pass/fixes.txt" "dismissed|$reason"
  output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a dismissal resting on the plan or scope is refused: $reason" no "$closed"
  expect_contains "it says what to do instead" "Fix it, move it to a named ticket or pull request, or ask the person" "$output"
done
for settlement in 'dismissed|pre-existing: the base prints the same line, and it is outside this ticket' 'dismissed|not so: the order in scope here is the saved one' 'dismissed|simplicity §P6 allows it, and §SH4 compared both' 'dismissed|§P6: the file is outside the path this guard reads' 'dismissed|clarity §C5: the name is not in scope in that function' 'dismissed|not so: §P6 the check is not in the printed output' 'dismissed|§P6: the check is not in the printed output' 'asked|the approved plan keeps it'; do
  write_settlement "$pass/fixes.txt" "$settlement"
  output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
  expect_eq "§SC3 a reason that answers the finding still settles it: $settlement" yes "$closed"
done
for reason in 'later' 'fails safe' 'needs a decision' 'pre-existing' 'checked: ; pick: keep it' 'checked: the ticket' 'checked: the ticket; pick:'; do
  printf 'open\tb.txt:1 a finding\t%s\n' "$reason" > "$pass/fixes.txt"
  output=$(write_record --rounds 1 --open 1 --pass "$pass") || true
  expect_contains "§SC3 an open line that does not say what was checked and the pick is refused: $reason" "One you can settle is fixed, dismissed or moved instead" "$output"
done
printf 'open\tb.txt:1 a finding\t%s\n' "$QUESTION" > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC3 open lines that do not number --open are refused" no "$closed"
expect_contains "it gives both counts" "fixes.txt has 1 open line(s), --open says 0" "$output"
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC4 a fixed line that names no test file is refused" no "$closed"
expect_contains "it says so" "b.txt is not a test file" "$output"
printf 'fixed\tb.txt:1 a finding\ttests/b.test.sh\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC4 a fixed line whose test the fixes did not change is refused" no "$closed"
expect_contains "it names the test" "don't add or change tests/b.test.sh" "$output"
mkdir -p "$repo/tests"
printf 'test\n' > "$repo/tests/b.test.sh"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC4 the record refuses the new content round 1 did not read, the test is checked first" no "$closed"
expect_not_contains "the fixed line itself is accepted once the test changed" "tests/b.test.sh" "$output"
rm -rf "$repo/tests"
printf 'skipped\tb.txt:1 a finding\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "an unknown status is refused" no "$closed"
expect_contains "it lists the statuses" "is not fixed, mechanical, dismissed, moved, asked, open or writer" "$output"
rm -f "$KC_SELF_CORRECT_DIR/$tree"

# §SC8 round 2's uses are each read: checked at the round close, not at the push (L).
make_pass uses 2 0
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
add_writers "$pass" 2
rm "$pass/round-2/uses.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC8 round 2 with no uses record is refused" no "$closed"
printf '  b.txt:3: use\n  a.txt:1: other use\n' > "$pass/round-2/uses.txt"
printf '  b.txt:3: use\tfine\tok\n' > "$pass/round-2/uses-verdicts.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC8 a use with no verdict, and a verdict with a one-word reason, are refused" no "$closed"
expect_contains "it counts the unjudged uses" "2 of 2 listed use(s) have no line" "$output"
printf '  b.txt:3: use\tfine\tread line 3, same name\n  a.txt:1: other use\tfine\tread line 1, it still sums\n' > "$pass/round-2/uses-verdicts.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC8 each use read and judged is recorded" yes "$closed"
rm -f "$KC_SELF_CORRECT_DIR/$tree"

make_pass three 2 0
output=$(write_record --rounds 3 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC1 a third round is refused: two rounds at most" no "$closed"
mkdir -p "$work_dir/no-verdicts/round-1/verdicts"
output=$(write_record --rounds 1 --open 0 --pass "$work_dir/no-verdicts") && closed=yes || closed=no
expect_eq "a round with no verdict blocks is refused" no "$closed"
expect_contains "it names the round" "round-1: no verdict blocks" "$output"
output=$(write_record --rounds 1 --open x --pass "$pass") && closed=yes || closed=no
expect_eq "--open must be a count" no "$closed"
expect_eq "check with no record for a tree" no "$(record_status check "$(printf 'a%.0s' {1..40})")"
# After round 2 (the last review round) the fixes that settle its findings are recorded without another
# round, when final.txt names every file they changed (§SC6).
tree2=$tree
make_pass settle 2 1
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
add_writers "$pass" 2
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/final.txt"
printf 'edited\n' >> "$repo/b.txt"
settle_tree=$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "§SC6 an edit after the last round to a file a final.txt fixed line names is recorded" yes "$closed"
expect_contains "the record says it was settled after the last round" "settled_from=$tree2" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$settle_tree")"
printf 'edited\n' >> "$repo/a.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "an edit to a file no final.txt line names is refused" no "$closed"
expect_contains "it names the file" "a.txt changed after round 2" "$output"
rm "$pass/final.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "with no final.txt the changed content is refused" no "$closed"
expect_contains "as before: it asks for a delta round" "review the delta" "$output"
git -C "$repo" checkout -q a.txt
# The person limited the rounds: --rounds-limited records their words and lets the fixes made after the
# last round settle through final.txt, as after the last round.
make_pass limited 1 1
printf 'mechanical\tb.txt:1 a finding\n' > "$pass/fixes.txt"
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/final.txt"
printf 'edited\n' >> "$repo/b.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && closed=yes || closed=no
expect_eq "without the person's limit a round 1 pass with later edits is refused" no "$closed"
expect_contains "it asks for a delta round" "review the delta" "$output"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds, just fix it") && closed=yes || closed=no
expect_eq "with --rounds-limited the edits settled in final.txt are recorded" yes "$closed"
expect_contains "and the record is clean: final.txt settles the one open finding" "(clean=yes)" "$output"
expect_contains "the record says what the person said" "rounds_limited=no more rounds, just fix it" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")")"
printf 'edited\n' >> "$repo/a.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "--rounds-limited still needs final.txt to name each changed file" no "$closed"
expect_contains "it names the file" "a.txt changed after round 1" "$output"
git -C "$repo" checkout -q a.txt b.txt
# A fix that reaches past round 1's changed files (a non-test file it did not touch) is the person's call:
# refused without --scope-approved, recorded with their words. A fix inside round 1's files asks nothing.
make_pass widened 1 1
printf 'b.txt\n' > "$pass/round-1/changed-files.txt"
: > "$pass/round-1/review.diff"
printf 'mechanical\tb.txt:1 a finding\n' > "$pass/fixes.txt"
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/final.txt"
printf 'edited\n' >> "$repo/b.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "scope: a fix inside round 1's files needs no scope words" yes "$closed"
# When pass-size.sh cannot run, the kinds of risk are unknown: the person is asked.
mkdir -p "$work_dir/lone/plugins"
cp -R "$(dirname "$tests_dir")" "$work_dir/lone/plugins/kc-process"
cp -R "$reviewer_scripts/.." "$work_dir/lone/plugins/kc-reviewer"
printf '#!/usr/bin/env bash\nexit 1\n' > "$work_dir/lone/plugins/kc-reviewer/scripts/pass-size.sh"
output=$(cd "$repo" && bash "$work_dir/lone/plugins/kc-process/scripts/self-correct-record.sh" write --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds" 2>&1) && closed=yes || closed=no
expect_eq "scope: with pass-size.sh failing, a fix is refused" no "$closed"
expect_contains "scope: it says pass-size.sh failed" "new risk: pass-size.sh failed" "$output"
rm -rf "$work_dir/lone"
printf 'fixed\tb.txt:1 a finding\tb.test.sh\n' >> "$pass/final.txt"
printf 'test\n' > "$repo/b.test.sh"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "scope: a fix that adds only a test outside round 1 needs no scope words" yes "$closed"
rm "$repo/b.test.sh"
rm "$repo/b.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "scope: a fix that adds a kind of risk round 1 did not have is refused" no "$closed"
expect_contains "scope: it names the new risk" "new risk: deletes a file" "$output"
git -C "$repo" checkout -q b.txt
printf 'edited\n' >> "$repo/b.txt"
printf 'fixed\tb.txt:1 a finding\ta.txt\n' >> "$pass/final.txt"
printf 'edited\n' >> "$repo/a.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "scope: a fix that edits a file outside round 1 is refused" no "$closed"
expect_contains "scope: it names the file and asks for the person's words" "outside round 1: a.txt" "$output"
expect_contains "scope: it names the option" "--scope-approved" "$output"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds" --scope-approved "yes, fix a.txt too") && closed=yes || closed=no
expect_eq "scope: with the person's words it is recorded" yes "$closed"
expect_contains "scope: the record keeps their words" "scope_approved=yes, fix a.txt too" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")")"
git -C "$repo" checkout -q a.txt b.txt
# --rounds-limited with a final.txt that settles fewer findings than the last round left is not clean.
make_pass unsettled 1 1
printf 'mechanical\tb.txt:1 a finding\n' > "$pass/fixes.txt"
printf 'open\tb.txt:1 a finding\tleft for the person\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "--rounds-limited with a settled-less final.txt does not close the review" no "$closed"
expect_contains "its record is not clean" "(clean=no)" "$output"
# A fixed line settles only a finding it names: an unrelated fixed line leaves the finding open.
make_pass unrelated 1 1
printf 'fixed\tsomething unrelated\tb.txt\n' > "$pass/final.txt"
printf 'edited\n' >> "$repo/b.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "a fixed line for an unrelated finding does not close the review" no "$closed"
expect_contains "its record is not clean: the round's finding is not settled" "(clean=no)" "$output"
printf 'fixed\tb.txt:1 reworded, same spot\tb.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_contains "a fixed line naming the finding's path:line settles it" "(clean=yes)" "$output"
git -C "$repo" checkout -q b.txt
# A location matches by its trailing path parts: a finding at src/shop/b.txt:1 is settled by a fixed
# line naming b.txt:1 or ./src/shop/b.txt:1, and the other way round; a different file of the same
# name at another line, or another file whose name only ends the same, settles nothing.
make_pass short_path 1 0
printf -- '- src/shop/b.txt:1 a finding\n' >> "$pass/round-1/verdicts/naming.txt"
printf 'edited\n' >> "$repo/b.txt"
for fixed_location in 'b.txt:1' './src/shop/b.txt:1' 'shop/b.txt:1'; do
  printf 'fixed\t%s reworded\tb.txt\n' "$fixed_location" > "$pass/final.txt"
  output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") || true
  expect_contains "a fixed line at $fixed_location settles the finding at src/shop/b.txt:1" "(clean=yes)" "$output"
done
for fixed_location in 'b.txt:2' 'ab.txt:1' 'other/b.txt:1'; do
  printf 'fixed\t%s reworded\tb.txt\n' "$fixed_location" > "$pass/final.txt"
  output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") || true
  expect_contains "a fixed line at $fixed_location leaves the finding at src/shop/b.txt:1 open" "(clean=no)" "$output"
done
# A finding and a fixed line that both name no path:line do not match on their empty locations; one
# whose text holds the finding's whole text settles it.
make_pass no_location 1 0
printf -- '- tidy the header comment\n' >> "$pass/round-1/verdicts/naming.txt"
printf 'edited\n' >> "$repo/b.txt"
printf 'fixed\tsomething unrelated\tb.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") || true
expect_contains "a fixed line and a finding with no location each stay apart" "(clean=no)" "$output"
printf 'fixed\ttidy the header comment, and the footer\tb.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") || true
expect_contains "a fixed line whose text holds the finding's text settles it" "(clean=yes)" "$output"
printf 'fixed\theader comment\tb.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") || true
expect_contains "a finding whose text holds the fixed line's text is settled by it" "(clean=yes)" "$output"
git -C "$repo" checkout -q b.txt
make_pass long_fixed 1 1
printf 'fixed\tsrc/shop/b.txt:1 reworded\tb.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") || true
expect_contains "a fixed line with the longer path settles a finding written with the short one" "(clean=yes)" "$output"
git -C "$repo" checkout -q b.txt
# One finding fixed across two files has two final.txt lines; it settles one finding, not two.
make_pass duplicated 1 1
printf -- '- a.txt:1 another finding\n' >> "$pass/round-1/verdicts/naming.txt"
printf 'fixed\tb.txt:1 a finding\tb.txt\nfixed\tb.txt:1 a finding\ta.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_eq "two final.txt lines for one finding do not settle the other" no "$closed"
expect_contains "it names the one left" "  a.txt:1 another finding" "$output"
printf 'fixed\tb.txt:1 a finding\tb.txt\nfixed\tb.txt:1 a finding\ta.txt\nfixed\ta.txt:1 another finding\ta.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && closed=yes || closed=no
expect_contains "two findings each settled, one across two files, is clean" "(clean=yes)" "$output"
expect_eq "check needs a tree hash" no "$(record_status check not-a-hash)"
expect_contains "help prints the usage" "self-correct-record.sh write" "$(bash "$scripts/self-correct-record.sh" help)"

# --- §SC6 a merge of the base into the branch is not an edit since the round --------------------
# Builds <name>: a base commit, a branch that adds b.txt (a five-line file) and a recorded round-1 pass of it.
make_branch_repo() {
  local name=$1
  mrepo="$work_dir/$name"
  git init -q -b main "$mrepo"
  printf 'one\n' > "$mrepo/a.txt"
  run_git_in "$mrepo" add -A
  run_git_in "$mrepo" commit -q -m base
  run_git_in "$mrepo" checkout -q -b feature
  printf 'l1\nl2\nl3\nl4\nl5\n' > "$mrepo/b.txt"
  run_git_in "$mrepo" add -A
  run_git_in "$mrepo" commit -q -m "branch work"
  mtree=$(cd "$mrepo" && bash "$reviewer_scripts/tree-hash.sh")
  mpass="$work_dir/$name-pass"
  mkdir -p "$mpass/round-1/verdicts"
  printf 'REVIEWER: r1\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' > "$mpass/round-1/verdicts/naming.txt"
  printf 'SOURCE: verify-topic-blocks.sh\n' > "$mpass/round-1/verdicts/verification.txt"
  printf 'HEAD_SHA=%s\nBASE=main\nTREE=%s\n' "$(git -C "$mrepo" rev-parse HEAD)" "$mtree" > "$mpass/round-1/meta.env"
}
merge_main_in() { # <file> <content>: a commit on main of that file, merged into the branch
  run_git_in "$mrepo" checkout -q main
  printf '%s\n' "$2" > "$mrepo/$1"
  run_git_in "$mrepo" add -A
  run_git_in "$mrepo" commit -q -m "main work on $1"
  run_git_in "$mrepo" checkout -q feature
  run_git_in "$mrepo" merge -q --no-edit main
}
write_in() { (cd "$mrepo" && bash "$scripts/self-correct-record.sh" write "$@" 2>&1); }

make_branch_repo merged
merge_main_in unrelated.txt "someone else's work"
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC6 a file only the base changed, merged in after the round, is not an edit since it" yes "$closed"
expect_not_contains "it does not name the base's file" "unrelated.txt" "$output"
expect_contains "and the record is clean" "(clean=yes)" "$output"

make_branch_repo merged-both
run_git_in "$mrepo" checkout -q main
printf 'l1\nl2\nl3\nl4\nl5\n' > "$mrepo/b.txt"
run_git_in "$mrepo" add -A
run_git_in "$mrepo" commit -q -m "main adds the same file start"
run_git_in "$mrepo" checkout -q feature
printf 'x\n' > "$mrepo/unrelated.txt"
merge_main_in unrelated.txt "from main"
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC6 a file both sides hold, with the branch's change the same before and after the merge, is not an edit" yes "$closed"

make_branch_repo merged-edit
merge_main_in unrelated.txt "someone else's work"
printf 'l1\nchanged\nl3\nl4\nl5\n' > "$mrepo/b.txt"
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC6 the branch's own edit after the merge is still refused" no "$closed"
expect_contains "it names the branch's file" "review the delta" "$output"
printf 'fixed\tl2 reworded\tb.txt\n' > "$mpass/final.txt"
output=$(write_in --rounds 1 --open 0 --pass "$mpass" --rounds-limited "stop at 1") && closed=yes || closed=no
expect_eq "§SC6 and settled by final.txt, listing only the branch's file" yes "$closed"

# --- §SC9 a later push has one round: the branch is on its remote -------------------------------
make_branch_repo pushed
git init -q --bare "$work_dir/remote.git"
run_git_in "$mrepo" remote add origin "$work_dir/remote.git"
run_git_in "$mrepo" push -q origin feature
edit_with_test() {
  printf 'l1\nchanged\nl3\nl4\nl5\n' > "$mrepo/b.txt"
  mkdir -p "$mrepo/tests"
  printf 'check b\n' > "$mrepo/tests/b.test.sh"
  printf 'fixed\tl2 reworded\ttests/b.test.sh\n' > "$mpass/fixes.txt"
  printf 'fixed\tl2 reworded\tb.txt\nfixed\tl2 reworded\ttests/b.test.sh\n' > "$mpass/final.txt"
}
edit_with_test
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC9 on its remote, an edit after round 1 needs the uses record" no "$closed"
expect_contains "it says what is missing" "round-1: no uses.txt and uses-verdicts.txt" "$output"
: > "$mpass/round-1/uses.txt"; : > "$mpass/round-1/uses-verdicts.txt"
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC9 on its remote, round 1 settled in final.txt is recorded with no words from the person" yes "$closed"
expect_contains "the record says the branch was on its remote" "on_remote=yes" "$(cat "$KC_SELF_CORRECT_DIR/$(cd "$mrepo" && bash "$reviewer_scripts/tree-hash.sh")")"
mv "$mpass/fixes.txt" "$mpass/fixes.keep"
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC9 on its remote, an edit with no fixes.txt naming its test is refused" no "$closed"
mv "$mpass/fixes.keep" "$mpass/fixes.txt"
rm "$mpass/final.txt"
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC9 on its remote, an edit no final.txt line names is refused" no "$closed"
make_branch_repo unpushed
edit_with_test
: > "$mpass/round-1/uses.txt"; : > "$mpass/round-1/uses-verdicts.txt"
output=$(write_in --rounds 1 --open 0 --pass "$mpass") && closed=yes || closed=no
expect_eq "§SC9 a branch not on a remote still needs another round, or the person's words" no "$closed"

finish

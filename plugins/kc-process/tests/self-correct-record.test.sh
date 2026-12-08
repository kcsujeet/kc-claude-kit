#!/usr/bin/env bash
# Tests scripts/self-correct-record.sh: the record is keyed on the content's tree hash (never a
# commit), is refused without verdict blocks, without fixes.txt after round 1 or with an open finding,
# and when the last round read other content; it says clean=yes only when nothing is open and the last
# round found nothing; a later commit of the same content still finds it, changed content does not.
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
  done
  printf 'grepped unit surface growth: 0 hits\n' > "$pass/kaizen.txt"
  if [ "$findings" -gt 0 ]; then
    printf -- '- b.txt:1 a finding\n' >> "$pass/round-$rounds/verdicts/naming.txt"
  fi
}
# Appends to fixes.txt the writer line of each round after the first: the agent that wrote the fixes it reviews.
add_writers() { local round; for ((round = 2; round <= $2; round++)); do printf 'writer\t%s\twriter-%s\n' "$round" "$round" >> "$1/fixes.txt"; done; }
write_record() { (cd "$repo" && bash "$scripts/self-correct-record.sh" write "$@" 2>&1); }
record_status() { (cd "$repo" && bash "$scripts/self-correct-record.sh" "$@" > /dev/null 2>&1) && echo yes || echo no; }

make_pass clean 1 0
output=$(write_record --rounds 1 --open 0 --size full --pass "$pass") && written=yes || written=no
expect_eq "a pass that found nothing is recorded" yes "$written"
expect_contains "it says clean" "clean=yes" "$output"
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
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "content that changed after the last round is refused" no "$written"
expect_contains "it says the delta needs a round" "review the delta" "$output"
git -C "$repo" checkout -q a.txt

# The review mode: a sequential pass leaves the same blocks and is recorded with its mode.
make_pass parallel-default 1 0
write_record --rounds 1 --open 0 --pass "$pass" > /dev/null
expect_contains "a pass that names no mode is recorded as parallel" "review_mode=parallel" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$tree")"
rm -f "$KC_SELF_CORRECT_DIR/$tree"
make_pass sequential 1 0
printf 'REVIEW_MODE=sequential\n' >> "$pass/round-1/meta.env"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a sequential pass is recorded" yes "$written"
expect_contains "the record notes the mode" "review_mode=sequential" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$tree")"
rm -f "$KC_SELF_CORRECT_DIR/$tree"
make_pass odd-mode 1 0
printf 'REVIEW_MODE=fast\n' >> "$pass/round-1/meta.env"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a mode that is neither is refused" no "$written"
expect_contains "it names the value" "REVIEW_MODE=fast is neither parallel nor sequential" "$output"
rm -f "$KC_SELF_CORRECT_DIR/$tree"

make_pass findings 1 1
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a last round with findings and nothing open is recorded" yes "$written"
expect_contains "but not clean" "clean=no" "$output"
expect_eq "check --clean refuses an unclean record" no "$(record_status check "$tree" --clean)"
output=$(write_record --rounds 1 --open 1 --pass "$pass") && written=yes || written=no
expect_eq "an open finding without fixes.txt is refused" no "$written"
expect_contains "it asks for fixes.txt" "fixes.txt" "$output"
printf 'open\tb.txt:1 a finding\tneeds a decision\n' > "$pass/fixes.txt"
output=$(write_record --rounds 1 --open 1 --pass "$pass") && written=yes || written=no
expect_eq "with fixes.txt it is recorded" yes "$written"
expect_contains "an open finding is never clean" "clean=no" "$output"

make_pass two-rounds 2 0
output=$(write_record --rounds 2 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "rounds after the first need fixes.txt" no "$written"
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a later round with no writer line in fixes.txt is refused" no "$written"
expect_contains "it names the missing writer line" "fixes.txt has no line 'writer<TAB>2<TAB><id>'" "$output"
add_writers "$pass" 2
output=$(write_record --rounds 2 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "two rounds and fixes.txt are recorded" yes "$written"
expect_contains "the last round found nothing: clean" "clean=yes" "$output"
# A fresh judge: the agent that wrote round 2's fixes does not grade them.
printf 'REVIEWER: writer-2\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' > "$pass/round-2/verdicts/naming.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a round graded by the agent that wrote its fixes is refused" no "$written"
expect_contains "it says to dispatch a fresh reviewer" "graded by writer-2, the agent that wrote this round's fixes: dispatch a fresh reviewer" "$output"
printf 'TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' > "$pass/round-2/verdicts/naming.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a later round's verdict file with no REVIEWER stamp is refused" no "$written"
expect_contains "it names the file" "naming.txt has no 'REVIEWER: <dispatch id>' line" "$output"
printf 'REVIEWER: reviewer-2\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' > "$pass/round-2/verdicts/naming.txt"
printf '1 fixes re-checked\n' > "$pass/round-2/verdicts/checklist.txt"
printf 'TOPIC: verification\nSTATUS: PASS\n' > "$pass/round-2/verdicts/verification.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a round graded by a fresh reviewer is written, and the session's own checklist and verification files need no stamp" yes "$written"
rm -f "$KC_SELF_CORRECT_DIR/$tree"

make_pass with-scope 1 0
printf 'SCOPE:\n- [PASS] §G1: one PR\n- [N/A] §G4: read whole\n' > "$pass/round-1/verdicts/scope.txt"
output=$(write_record --rounds 1 --open 0 --size full --pass "$pass")
expect_contains "a SCOPE: block's boxes in the next file are not counted as findings: clean" "clean=yes" "$output"

make_pass broken-use 2 0
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
add_writers "$pass" 2
printf '  b.txt:3: use\tbreaks\tline 3 reads the old name\n' > "$pass/round-2/uses-verdicts.txt"
output=$(write_record --rounds 2 --open 0 --pass "$pass")
expect_contains "a use marked breaks keeps the record unclean" "clean=no" "$output"

# The kaizen record (kc-engineer:kaizen §KZ8): a receipt line and a verdict for each unit touched-units.sh lists.
make_pass kaizen 1 0
printf 'diff --git a/b.txt b/b.txt\nnew file mode 100644\n--- /dev/null\n+++ b/b.txt\n@@ -0,0 +1 @@\n+new\ndiff --git a/shop.rb b/shop.rb\nnew file mode 100644\n--- /dev/null\n+++ b/shop.rb\n@@ -0,0 +1 @@\n+require_relative "./helper"\n' > "$pass/round-1/review.diff"
rm "$pass/kaizen.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "§KZ8 a pass with no kaizen.txt is refused" no "$written"
expect_contains "it says how to fix it" "no kaizen.txt" "$output"
printf 'shop.rb\tfine: new caller, nothing grew\n./helper\ttidied: removed dead branch\n' > "$pass/kaizen.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "§KZ8 a kaizen.txt without the receipt line is refused" no "$written"
expect_contains "it names the receipt line" "grepped unit surface growth: N hits" "$output"
printf 'grepped unit surface growth: 2 hits\nshop.rb\tfine: new caller, nothing grew\n./helper\tfine: ok\n' > "$pass/kaizen.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "§KZ8 a fine verdict under three words does not count" no "$written"
expect_contains "it names the unit with no verdict, an import of a file outside the diff" "./helper" "$output"
printf 'grepped unit surface growth: 2 hits\nshop.rb\tfine: new caller, nothing grew\n./helper\ttidied: removed dead branch\n' > "$pass/kaizen.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "§KZ8 a complete kaizen.txt is accepted" yes "$written"
rm -f "$KC_SELF_CORRECT_DIR/$tree"

make_pass four 3 0
output=$(write_record --rounds 4 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "a fourth round is refused" no "$written"
mkdir -p "$work_dir/no-verdicts/round-1/verdicts"
output=$(write_record --rounds 1 --open 0 --pass "$work_dir/no-verdicts") && written=yes || written=no
expect_eq "a round with no verdict blocks is refused" no "$written"
expect_contains "it names the round" "round-1: no verdict blocks" "$output"
output=$(write_record --rounds 1 --open x --pass "$pass") && written=yes || written=no
expect_eq "--open must be a count" no "$written"
expect_eq "check with no record for a tree" no "$(record_status check "$(printf 'a%.0s' {1..40})")"
# After round 3 (the last review round) the fixes that settle its findings are recorded without another
# round, when final.txt names every file they changed (§SC6).
tree3=$tree
make_pass settle 3 1
printf 'mechanical\tb.txt:1 rename\n' > "$pass/fixes.txt"
add_writers "$pass" 3
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/final.txt"
printf 'edited\n' >> "$repo/b.txt"
settle_tree=$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")
output=$(write_record --rounds 3 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "§SC6 a post-round-3 edit to a file a final.txt fixed line names is recorded" yes "$written"
expect_contains "the record says it was settled after round 3" "settled_from=$tree3" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$settle_tree")"
printf 'edited\n' >> "$repo/a.txt"
output=$(write_record --rounds 3 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "an edit to a file no final.txt line names is refused" no "$written"
expect_contains "it names the file" "a.txt changed after round 3" "$output"
rm "$pass/final.txt"
output=$(write_record --rounds 3 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "with no final.txt the changed content is refused" no "$written"
expect_contains "as before: it asks for a delta round" "review the delta" "$output"
git -C "$repo" checkout -q a.txt
# The person limited the rounds: --rounds-limited records their words and lets the fixes made after the
# last round settle through final.txt, as after round 3.
make_pass limited 1 1
printf 'open\tb.txt:1 a finding\tfixed after the person said stop\n' > "$pass/fixes.txt"
printf 'fixed\tb.txt:1 a finding\tb.txt\n' > "$pass/final.txt"
printf 'edited\n' >> "$repo/b.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass") && written=yes || written=no
expect_eq "without the person's limit a round 1 pass with later edits is refused" no "$written"
expect_contains "it asks for a delta round" "review the delta" "$output"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds, just fix it") && written=yes || written=no
expect_eq "with --rounds-limited the edits settled in final.txt are recorded" yes "$written"
expect_contains "and the record is clean: final.txt settles the one open finding" "(clean=yes)" "$output"
expect_contains "the record says what the person said" "rounds_limited=no more rounds, just fix it" "$(cd "$repo" && bash "$scripts/self-correct-record.sh" check "$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")")"
printf 'edited\n' >> "$repo/a.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && written=yes || written=no
expect_eq "--rounds-limited still needs final.txt to name each changed file" no "$written"
expect_contains "it names the file" "a.txt changed after round 1" "$output"
git -C "$repo" checkout -q a.txt b.txt
# --rounds-limited with a final.txt that settles fewer findings than the last round left is not clean.
make_pass unsettled 1 1
printf 'open\tb.txt:1 a finding\tnot fixed\n' > "$pass/fixes.txt"
printf 'open\tb.txt:1 a finding\tleft for the person\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && written=yes || written=no
expect_eq "--rounds-limited with a settled-less final.txt still writes a record" yes "$written"
expect_contains "but it is not clean" "(clean=no)" "$output"
# A fixed line settles only a finding it names: an unrelated fixed line leaves the finding open.
make_pass unrelated 1 1
printf 'fixed\tsomething unrelated\tb.txt\n' > "$pass/final.txt"
printf 'edited\n' >> "$repo/b.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && written=yes || written=no
expect_eq "a fixed line for an unrelated finding still writes a record" yes "$written"
expect_contains "but it is not clean: the round's finding is not settled" "(clean=no)" "$output"
printf 'fixed\tb.txt:1 reworded, same spot\tb.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && written=yes || written=no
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
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && written=yes || written=no
expect_eq "two final.txt lines for one finding still write a record" yes "$written"
expect_contains "but two findings left and one settled is not clean" "(clean=no)" "$output"
printf 'fixed\tb.txt:1 a finding\tb.txt\nfixed\tb.txt:1 a finding\ta.txt\nfixed\ta.txt:1 another finding\ta.txt\n' > "$pass/final.txt"
output=$(write_record --rounds 1 --open 0 --pass "$pass" --rounds-limited "no more rounds") && written=yes || written=no
expect_contains "two findings each settled, one across two files, is clean" "(clean=yes)" "$output"
expect_eq "check needs a tree hash" no "$(record_status check not-a-hash)"
expect_contains "help prints the usage" "self-correct-record.sh write" "$(bash "$scripts/self-correct-record.sh" help)"

finish

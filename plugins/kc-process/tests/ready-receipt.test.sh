#!/usr/bin/env bash
# Tests scripts/ready-receipt.sh. A pass receipt checks only that the pushed content is the reviewed
# content (a kc-process:self-correct record for the commit's tree) and that nothing is open (the
# record's open count, and every PR comment answered): the pass folder is not read again, since
# self-correct-record.sh write, the round close, checked it once (L). The receipt is clean only when the
# record is clean and nothing is open.
# §H13: a later-round --after receipt needs the record, and grades the body only with --body-changed.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
# The stub verdicts grade a one-box X1 checklist, not the kit's real ones.
mkdir -p "$work_dir/no-checklists"
export KC_TOPIC_CHECKLIST_ROOT="$work_dir/no-checklists"
scripts="$(dirname "$tests_dir")/scripts"
reviewer_scripts="$(dirname "$tests_dir")/../kc-reviewer/scripts"
export KC_READY_DIR="$work_dir/receipts"
export KC_SELF_CORRECT_DIR="$work_dir/self-correct"
# A stub gh with no PR for the branch, so a receipt write never reaches the network; the unanswered-comment
# cases below point KC_GH_ROUTES at a PR with comments.
gh_fixtures="$tests_dir/../../kc-reviewer/tests/fixtures/unanswered-pr-comments"
use_gh_fixtures "$gh_fixtures/none"

# A 40-character commit id made of <char>, for a commit no clone has.
make_fake_sha() { printf '%040d' 0 | tr 0 "$1"; }
run_git() { git -C "$repo" -c user.name=t -c user.email=t@example.test "$@"; }
commit_all() { run_git add -A && run_git commit -q -m "$1" && run_git rev-parse HEAD; }

# Builds the repo for one case: round 1 changes shop/total.sh and adds shop/tax.sh, and its fixes
# append a line to each and add shop/total.test.sh.
build_repo() {
  repo="$work_dir/repo-$RANDOM$RANDOM"
  git init -q -b main "$repo"
  mkdir -p "$repo/shop"
  printf '#!/bin/sh\necho base1\necho base2\n' > "$repo/shop/total.sh"
  base=$(commit_all base)
  printf 'echo r1\n' >> "$repo/shop/total.sh"
  printf '#!/bin/sh\necho tax1\n' > "$repo/shop/tax.sh"
  round_one=$(commit_all "round 1")
  printf 'echo f1\n' >> "$repo/shop/total.sh"
  printf '#!/bin/sh\ntest -n x\n' > "$repo/shop/total.test.sh"
  fixed_head=$(commit_all "round 1 fixes")
}

# A pass folder: the receipt only names it.
build_pass() {
  pass_dir="$work_dir/pass-$RANDOM$RANDOM"
  mkdir -p "$pass_dir"
}

# Runs a write for <sha> and checks the verdict; the output stays in $last_output.
last_output=""
# Leaves a clean kc-process:self-correct record for <sha>'s content, as the pass before the receipt does.
seed_record() {
  local tree
  tree=$(git -C "$repo" rev-parse -q --verify "$1^{tree}" 2>/dev/null) || return 0
  mkdir -p "$KC_SELF_CORRECT_DIR"
  printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"
}
expect_write() {
  local expectation=$1 label=$2 sha=$3 actual=written
  shift 3
  [ "${NO_SEED:-}" = 1 ] || seed_record "$sha"
  last_output=$(cd "$repo" && bash "$scripts/ready-receipt.sh" write "$sha" "$@" 2>&1) || actual=refused
  expect_eq "$label" "$expectation" "$actual"
}
expect_said() { expect_contains "$1" "$2" "$last_output"; }

# A pass with fixes, and one with none, are written.
build_repo
build_pass
expect_write written "a pass whose content has a clean record is written" "$fixed_head" --rounds 1 --open 0 --size full --pass "$pass_dir"
expect_contains "the receipt names its pass folder" "pass=$pass_dir" "$(bash "$scripts/ready-receipt.sh" check "$fixed_head")"
written_pass_head=$fixed_head
expect_write written "a second commit of a recorded content is written too" "$round_one" --rounds 1 --open 0 --size small --pass "$pass_dir"
expect_contains "the receipt records the pass's size" "size=small" "$(bash "$scripts/ready-receipt.sh" check "$round_one")"
expect_eq "it prints only the receipt line (and the note that PR comments were not checked)" "receipt written: $KC_READY_DIR/$round_one" "$(printf '%s\n' "$last_output" | grep -v '^unanswered-pr-comments:')"

# A PR comment its author has not answered refuses the receipt, for a pass and for --after.
rm -f "$KC_READY_DIR/$round_one"
export KC_GH_ROUTES="$gh_fixtures/unanswered/routes.tsv"
expect_write refused "a pass is refused while the PR has an unanswered comment" "$round_one" --rounds 1 --open 0 --size small --pass "$pass_dir"
expect_said "it names the inline comment by path:line and author" "src/total.ts:12 @review-bot[bot]"
expect_said "it names the top-level human comment, and a top-level bot comment is skipped" "top-level @sam"
expect_eq "no receipt is written" absent "$([ -e "$KC_READY_DIR/$round_one" ] && echo present || echo absent)"
export KC_GH_ROUTES="$gh_fixtures/answered/routes.tsv"
expect_write written "the same pass is written once the author has replied to every comment" "$round_one" --rounds 1 --open 0 --size small --pass "$pass_dir"
export KC_GH_ROUTES="$gh_fixtures/unanswered/routes.tsv"
expect_write refused "an --after write is refused while the PR has an unanswered comment" "$fixed_head" --after "$round_one"
expect_said "it names the unanswered comment" "src/total.ts:12 @review-bot[bot]"
export KC_GH_ROUTES="$gh_fixtures/none/routes.tsv"

# The other receipts (fixes after the pass go --after, with no round: §H5), the flags and the usage.
build_repo
build_pass
expect_write written "a pass to follow is written" "$fixed_head" --rounds 1 --open 0 --pass "$pass_dir"
pass_head=$fixed_head
printf 'echo picked\n' >> "$repo/shop/total.sh"
picked_fix=$(commit_all "a fix the user picked")
expect_write refused "--after refuses a pass with no receipt" "$picked_fix" --after "$(make_fake_sha c)"
rm -f "$KC_SELF_CORRECT_DIR/$(git -C "$repo" rev-parse "$picked_fix^{tree}")"
NO_SEED=1 expect_write refused "--after with no clean self-correct record for the new content is refused" "$picked_fix" --after "$pass_head"
expect_said "it says the new content needs a clean record" "has no clean kc-process:self-correct record for its content"
expect_eq "no receipt is written without the record" absent "$([ -e "$KC_READY_DIR/$picked_fix" ] && echo present || echo absent)"
expect_write written "--after follows a pass with a receipt, given a clean record and a reply on every comment" "$picked_fix" --after "$pass_head"
expect_write refused "§H9: --no-video with no words is refused" "$pass_head" --rounds 1 --open 0 --pass "$pass_dir" --no-video ""
expect_write written "§H9: a pass records the person's no to a video word for word" "$pass_head" --rounds 1 --open 0 --pass "$pass_dir" --no-video "no video for this one"
expect_contains "§H9: the receipt holds the words" "no-video=no video for this one" "$(bash "$scripts/ready-receipt.sh" check "$pass_head")"
expect_write written "§H9: an --after receipt keeps the pass's recorded no" "$picked_fix" --after "$pass_head"
expect_contains "§H9: the --after receipt holds the words too" "no-video=no video for this one" "$(bash "$scripts/ready-receipt.sh" check "$picked_fix")"
expect_write refused "--body-changed grades the checklist again: refused without --verdicts" "$picked_fix" --after "$pass_head" --body-changed
expect_said "it asks for fresh verdicts" "graded again: pass --verdicts"
expect_write refused "--body-changed goes with --after" "$picked_fix" --body-changed
expect_write refused "--after refuses a commit that does not descend from the pass" "$base" --after "$pass_head"
expect_said "it says why" "does not descend from $pass_head"
expect_write refused "an unknown size is refused" "$fixed_head" --rounds 1 --open 0 --size tiny --pass "$pass_dir"
expect_write refused "an --open that is no count is refused" "$fixed_head" --rounds 1 --open some --pass "$pass_dir"
expect_said "it asks for a count" "--open is a count"
expect_write written "--checklist needs no pass folder" "$(make_fake_sha e)" --checklist
expect_contains "--checklist records the walk" "checklist=walked" "$(bash "$scripts/ready-receipt.sh" check "$(make_fake_sha e)")"
# A checklist with `ledger: true` needs the look-back's ledger, and it must pass.
build_repo
mkdir -p "$repo/.claude"
printf -- '---\nledger: true\n---\n# Hand-off checklist\n' > "$repo/.claude/hand-off-checklist.md"
printf -- '- [ ] §X2 Totals print cents.\n' > "$repo/RULES.md"
lesson_head=$(commit_all "lesson")
run_git update-ref refs/remotes/origin/main "$base"
run_git symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
expect_write refused "a checklist asking for the ledger refuses a receipt without one" "$lesson_head" --checklist
expect_said "it asks for the ledger" "pass --ledger <dir>"
ledger_dir=$work_dir/ledger-$RANDOM
record_fields=$'\tclass:a total that drops cents\texamples:an order total; a refund amount; a tax line\tmust-not-fire:a total that is a whole number of units\tmechanism:check\tproof:shop/total.test.sh\tladder:a rounding slip -> a total test -> a total that drops cents\thome:shop/total.sh\tpurpose:sums an order'
mkdir -p "$ledger_dir"
printf 'F1\ttyped\tprint cents\nF2\ttyped\tgo ahead\n' > "$ledger_dir/feedback.tsv"
printf 'approved\tgo ahead\nF1\tlesson\t§X2%s\n' "$record_fields" > "$ledger_dir/ledger.tsv"
expect_write refused "a ledger with an item left out is refused" "$lesson_head" --checklist --ledger "$ledger_dir"
expect_said "it names the item" "F2: no verdict in the ledger"
printf 'approved\tgo ahead\nF1\tlesson\t§X3%s\nF2\tnot-feedback\tthe go-ahead\n' "$record_fields" > "$ledger_dir/ledger.tsv"
expect_write refused "a lesson the PR doesn't add is refused" "$lesson_head" --checklist --ledger "$ledger_dir"
printf -- '+- **X3.** From the sibling repo\n' > "$ledger_dir/sibling.diff"
expect_write written "a lesson added by a sibling repo's diff beside the ledger counts" "$lesson_head" --checklist --ledger "$ledger_dir"
rm "$ledger_dir/sibling.diff"
printf 'approved\tgo ahead\nF1\tlesson\t§X2%s\nF2\tnot-feedback\tthe go-ahead\n' "$record_fields" > "$ledger_dir/ledger.tsv"
expect_write written "a complete ledger whose lessons the PR adds is written" "$lesson_head" --checklist --ledger "$ledger_dir"
printf 'approved\tgo ahead\nF1\tlesson\t§X2\nF2\tnot-feedback\tthe go-ahead\n' > "$ledger_dir/ledger.tsv"
expect_write refused "a lesson with no class, examples, mechanism or proof is refused" "$lesson_head" --checklist --ledger "$ledger_dir"
expect_said "it names the missing field" "F1: lesson is missing class:"
printf 'approved\tgo ahead\nF1\tlesson\t§X2%s\nF2\tnot-feedback\tthe go-ahead\n' "$record_fields" > "$ledger_dir/ledger.tsv"
# `public: true` makes the PR's own diff a --public-diff: it must name no client term.
terms_file=$work_dir/terms.txt
printf 'cents\n' > "$terms_file"
printf -- '---\nledger: true\npublic: true\n---\n# Hand-off checklist\n' > "$repo/.claude/hand-off-checklist.md"
public_head=$(commit_all "public checklist")
expect_write written "public: true with no terms file asks for no client-term check" "$public_head" --checklist --ledger "$ledger_dir"
last_output=$(cd "$repo" && KC_CLIENT_TERMS=$terms_file bash "$scripts/ready-receipt.sh" write "$public_head" --checklist --ledger "$ledger_dir" 2>&1) && actual=written || actual=refused
expect_eq "public: true refuses a PR diff that names a client term" refused "$actual"
expect_said "it names the term" "names client term \"cents\""
printf -- '---\nledger: true\n---\n# Hand-off checklist\n' > "$repo/.claude/hand-off-checklist.md"
private_head=$(commit_all "private checklist")
last_output=$(cd "$repo" && KC_CLIENT_TERMS=$terms_file bash "$scripts/ready-receipt.sh" write "$private_head" --checklist --ledger "$ledger_dir" 2>&1) && actual=written || actual=refused
expect_eq "without public: true the same diff is not checked for client terms" written "$actual"
# A covered rule must have existed before this PR: the base's rules, or a sibling repo's folder.
printf 'approved\tgo ahead\nF1\tcovered\t§X2\tadded here, not missed\tlesson:§X2%s\nF2\tnot-feedback\tthe go-ahead\n' "$record_fields" > "$ledger_dir/ledger.tsv"
expect_write refused "a rule this PR adds is not covered" "$lesson_head" --checklist --ledger "$ledger_dir"
expect_said "it says the rule wasn't there" "F1: covered by §X2, which no rule file had"
mkdir -p "$ledger_dir/sibling-rules"
printf -- '- **X2.** In the sibling repo\n' > "$ledger_dir/sibling-rules/rules.md"
expect_write written "a rule from a sibling repo's rules folder counts as covered" "$lesson_head" --checklist --ledger "$ledger_dir"
rm -r "$ledger_dir/sibling-rules"
printf 'approved\tgo ahead\nF1\tlesson\t§X2%s\nF2\tnot-feedback\tthe go-ahead\n' "$record_fields" > "$ledger_dir/ledger.tsv"
expect_write refused "--ledger without --checklist is a usage error" "$lesson_head" --after "$lesson_head" --ledger "$ledger_dir"
expect_said "it says where --ledger goes" "--ledger goes with --checklist"
expect_write refused "--ledger with no folder is a usage error" "$lesson_head" --checklist --ledger
orphan=$(run_git commit-tree "$(run_git write-tree)" -m orphan)
expect_write refused "a commit with no history in common with the default branch is refused" "$orphan" --checklist --ledger "$ledger_dir"
expect_said "it says so" "shares no commit with origin/main"
run_git symbolic-ref --delete refs/remotes/origin/HEAD
run_git checkout -q --detach
run_git branch -q -f main "$base"
expect_write written "with no origin/HEAD, the default branch is main" "$lesson_head" --checklist --ledger "$ledger_dir"
rm -f "$ledger_dir/ledger.tsv"
expect_write refused "a ledger folder without the ledger is refused" "$lesson_head" --checklist --ledger "$ledger_dir"
expect_said "it names both files" "$ledger_dir needs feedback.tsv and ledger.tsv"
printf 'approved\tgo ahead\nF1\tlesson\t§X2%s\n' "$record_fields" > "$ledger_dir/ledger.tsv"
rm -f "$ledger_dir/feedback.tsv"
expect_write refused "a ledger folder without the feedback list is refused" "$lesson_head" --checklist --ledger "$ledger_dir"
expect_said "it names both files" "$ledger_dir needs feedback.tsv and ledger.tsv"

# Only `ledger: true` in the checklist's front matter asks for the ledger.
printf -- '---\nname: kit\n---\n# Hand-off checklist\n' > "$repo/.claude/hand-off-checklist.md"
expect_write written "front matter without ledger: true asks for no ledger" "$lesson_head" --checklist
printf -- '---\nname: kit\n---\nledger: true\n' > "$repo/.claude/hand-off-checklist.md"
expect_write written "ledger: true in the body, not the front matter, asks for no ledger" "$lesson_head" --checklist
rm "$repo/.claude/hand-off-checklist.md"
expect_write written "a repo with no checklist asks for no ledger" "$lesson_head" --checklist
expect_eq "and prints nothing else" "receipt written: $KC_READY_DIR/$lesson_head" "$last_output"

expect_write refused "--after refuses a commit with only the checklist's receipt" "$(make_fake_sha 9)" --after "$(make_fake_sha e)"
if bash "$scripts/ready-receipt.sh" check "$(make_fake_sha e)" --pass >/dev/null; then
  record "check --pass refuses a checklist receipt" fail "it passed"
else
  record "check --pass refuses a checklist receipt" ok
fi
expect_contains "check --pass prints a pass receipt" "rounds=1" "$(bash "$scripts/ready-receipt.sh" check "$written_pass_head" --pass)"
check_status=0
bash "$scripts/ready-receipt.sh" check "$(make_fake_sha e)" --other >/dev/null 2>&1 || check_status=$?
expect_eq "check with anything but --pass after the SHA prints the usage" 2 "$check_status"
if bash "$scripts/ready-receipt.sh" check "$(make_fake_sha b)" >/dev/null; then
  record "check fails for a commit without a receipt" fail "check passed"
else
  record "check fails for a commit without a receipt" ok
fi
usage_text=$(bash "$scripts/ready-receipt.sh" 2>&1 || true)
expect_contains "no arguments print the usage" "ready-receipt.sh write <sha> [--rounds <n>] [--open <n>] [--pass <dir>]" "$usage_text"
expect_eq "the usage has the header's lines without their comment marks" 0 "$(printf '%s\n' "$usage_text" | grep -c '^#' || true)"

# Checklist verdicts (§H7): the hand-off checklist's boxes each get PASS, or N/A with a reason; a
# box with no line, FAIL, or N/A with no reason is unmet, and is named.
build_repo
mkdir -p "$repo/.claude"
printf -- '# Hand-off checklist\n\n- [ ] The shop total is documented in the README for readers.\n- [ ] Screenshots are attached to the description.\n' > "$repo/.claude/hand-off-checklist.md"
with_checklist=$(commit_all "add the checklist")
graded="$work_dir/graded.md"
verdict_check() {
  verdict_status=0
  verdict_output=$(bash "$scripts/ready-receipt.sh" check "$1" --checklist --repo "$repo" 2>&1) || verdict_status=$?
}
record_verdicts() {
  (cd "$repo" && bash "$scripts/ready-receipt.sh" write "$with_checklist" --verdicts "$graded" "$@" >/dev/null 2>&1)
}
verdict_check "$with_checklist"
expect_eq "no verdicts recorded: the checklist is unmet" 1 "$verdict_status"
expect_contains "it counts the boxes" "no verdicts recorded for the 2 boxes" "$verdict_output"
verdict_check "$base"
expect_eq "a commit whose repo has no checklist file needs no verdicts" 0 "$verdict_status"
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [N/A: no screen changed] Screenshots are attached to the description.\n' > "$graded"
record_verdicts
verdict_check "$with_checklist"
expect_eq "every box PASS or N/A with a reason is met" 0 "$verdict_status"
expect_eq "the receipt itself is untouched by verdicts alone" no "$(bash "$scripts/ready-receipt.sh" check "$with_checklist" >/dev/null 2>&1 && echo yes || echo no)"
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [FAIL] Screenshots are attached to the description.\n' > "$graded"
record_verdicts
verdict_check "$with_checklist"
expect_eq "a FAIL box is unmet" 1 "$verdict_status"
expect_eq "it names the box, one line" "FAIL: Screenshots are attached to the description." "$verdict_output"
printf -- '- [PASS] The shop total is documented in the README for readers.\n' > "$graded"
record_verdicts
verdict_check "$with_checklist"
expect_eq "a box with no line is unmet" "no verdict: Screenshots are attached to the description." "$verdict_output"
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [N/A] Screenshots are attached to the description.\n' > "$graded"
record_verdicts
verdict_check "$with_checklist"
expect_eq "N/A with no reason is unmet" "N/A without a reason: Screenshots are attached to the description." "$verdict_output"
printf -- '- [PASS] The shop total is documented in the READ\n- [PASS] Screenshots are attached to the desc\n' > "$graded"
record_verdicts
verdict_check "$with_checklist"
expect_eq "a box named by its first 20+ characters counts" 0 "$verdict_status"
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [PASS] Screenshots\n' > "$graded"
record_verdicts
verdict_check "$with_checklist"
expect_eq "a box named by fewer than 20 characters does not count" 1 "$verdict_status"
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [PASS] Screenshots are attached to the description.\n' > "$graded"
record_verdicts --task ABC-1
printf -- '\n- [ ] A new box.\n' >> "$repo/.claude/hand-off-checklist.md"
changed_checklist=$(commit_all "a new box")
verdict_check "$changed_checklist"
expect_contains "a changed checklist has no verdicts yet" "no verdicts recorded for the 3 boxes" "$verdict_output"
verdict_check "$with_checklist"
expect_eq "verdicts stay with the commit they graded" 0 "$verdict_status"
# --task: found by key, with no repo.
expect_eq "check-task finds the verdicts by key" 0 "$(bash "$scripts/ready-receipt.sh" check-task ABC-1 >/dev/null 2>&1; echo $?)"
expect_contains "check-task with no verdicts for the key says so" "no checklist receipt names ABC-2" "$(bash "$scripts/ready-receipt.sh" check-task ABC-2 2>&1 || true)"
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [FAIL] Screenshots are attached to the description.\n' > "$graded"
record_verdicts --task ABC-3
expect_contains "check-task names an unmet box" "FAIL: Screenshots are attached" "$(bash "$scripts/ready-receipt.sh" check-task ABC-3 2>&1 || true)"
# The newest verdicts for a key count: a re-recorded walk replaces an older one.
printf 'task=ABC-9\nbox\tFAIL\told box\n' > "$KC_READY_DIR/aaaa.checklist"
touch -t 202001010000 "$KC_READY_DIR/aaaa.checklist"
printf 'task=ABC-9\nbox\tPASS\tnew box\n' > "$KC_READY_DIR/zzzz.checklist"
expect_eq "check-task reads the newest verdicts for the key" 0 "$(bash "$scripts/ready-receipt.sh" check-task ABC-9 >/dev/null 2>&1; echo $?)"
rm "$KC_READY_DIR/aaaa.checklist" "$KC_READY_DIR/zzzz.checklist"
# --after copies a pass's verdicts when the checklist is unchanged, and not when it changed.
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [PASS] Screenshots are attached to the description.\n- [PASS] A new box.\n' > "$graded"
(cd "$repo" && bash "$scripts/ready-receipt.sh" write "$changed_checklist" --verdicts "$graded" >/dev/null 2>&1)
printf 'rounds=1\n' > "$KC_READY_DIR/$changed_checklist"
printf 'echo fix\n' >> "$repo/shop/total.sh"
fix_head=$(commit_all "fix")
expect_write written "--after on a fix commit" "$fix_head" --after "$changed_checklist"
verdict_check "$fix_head"
expect_eq "--after copies the pass's verdicts when the checklist is unchanged" 0 "$verdict_status"
printf '%s\n' "- [ ] changed again" >> "$repo/.claude/hand-off-checklist.md"
fix4_head=$(commit_all "the checklist changed in a fix")
expect_write written "--after when the checklist changed since the pass" "$fix4_head" --after "$changed_checklist"
verdict_check "$fix4_head"
expect_eq "--after copies nothing when the checklist changed since the pass" 1 "$verdict_status"
# --body-changed: the checklist is graded again, so the pass's verdicts are not copied and --verdicts is required.
printf 'echo fix5\n' >> "$repo/shop/total.sh"
fix5_head=$(commit_all "a fix that changes the PR body")
printf -- '- [PASS] The shop total is documented in the README for readers.\n- [PASS] Screenshots are attached to the description.\n- [PASS] A new box.\n- [PASS] changed again\n' > "$work_dir/graded-fresh.md"
expect_write written "--after --body-changed with fresh verdicts" "$fix5_head" --after "$changed_checklist" --body-changed --verdicts "$work_dir/graded-fresh.md"
verdict_check "$fix5_head"
expect_eq "the fresh verdicts are the ones recorded" 0 "$verdict_status"
# --checklist with --verdicts writes both.
expect_write written "--checklist with --verdicts" "$with_checklist" --checklist --verdicts "$graded"
expect_contains "the receipt records the walk" "checklist=walked" "$(bash "$scripts/ready-receipt.sh" check "$with_checklist")"
verdict_check "$with_checklist"
expect_eq "and the verdicts" 0 "$verdict_status"
expect_write refused "a graded file that does not exist is refused" "$with_checklist" --verdicts "$work_dir/nope.md"


# L: the receipt reads the record, not the pass folder. An empty pass folder, or none at all, is fine;
# an unclean record or an open count makes the receipt unclean.
build_repo
rm -f "$KC_READY_DIR"/*
expect_write written "L a pass receipt needs no pass folder: the record is the round close's check" "$fixed_head"
expect_contains "L the rounds come from the record" "rounds=1" "$(cat "$KC_READY_DIR/$fixed_head")"
expect_contains "L a clean record with nothing open is a clean receipt" "clean=yes" "$(cat "$KC_READY_DIR/$fixed_head")"
expect_write written "L a pass folder holding no rounds is not read again" "$fixed_head" --rounds 1 --open 0 --pass "$work_dir/missing-pass"
tree=$(git -C "$repo" rev-parse "$fixed_head^{tree}")
printf 'tree=%s\nrounds=2\nopen=0\nclean=no\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"
NO_SEED=1 expect_write written "L an unclean record still gets a receipt for review" "$fixed_head"
expect_contains "L but not a clean one" "clean=no" "$(cat "$KC_READY_DIR/$fixed_head")"
expect_eq "L check --clean refuses it" refused "$( (cd "$repo" && bash "$scripts/ready-receipt.sh" check "$fixed_head" --clean >/dev/null 2>&1) && echo found || echo refused)"
printf 'tree=%s\nrounds=1\nopen=1\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"
NO_SEED=1 expect_write written "L a record with a finding open gets a receipt" "$fixed_head"
expect_contains "L that is not clean" "clean=no" "$(cat "$KC_READY_DIR/$fixed_head")"
expect_write refused "L a commit no clone has is refused" "$(make_fake_sha d)"
expect_contains "L help names no preflight mode: the round close is the one check" "absent" "$(bash "$scripts/ready-receipt.sh" help | grep -q -- --preflight && echo present || echo absent)"


# kc-process:self-correct's record: a pass receipt needs a record for the commit's content (its tree), and the
# receipt then answers for the content, whichever commit holds it.
build_repo
build_pass
rm -rf "$KC_SELF_CORRECT_DIR"
rm -f "$KC_READY_DIR"/*
last_output=$(cd "$repo" && bash "$scripts/ready-receipt.sh" write "$fixed_head" --rounds 1 --open 0 --size full --pass "$pass_dir" 2>&1) && actual=written || actual=refused
expect_eq "a pass with no kc-process:self-correct record for its content is refused" refused "$actual"
expect_said "it names the missing record and the skill" "no kc-process:self-correct record for this content"
expect_said "it names the tree" "$(git -C "$repo" rev-parse "$fixed_head^{tree}")"
expect_write written "with the record the same pass is written" "$fixed_head" --rounds 1 --open 0 --size full --pass "$pass_dir"
expect_contains "the receipt names the tree it covers" "tree=$(git -C "$repo" rev-parse "$fixed_head^{tree}")" "$(cat "$KC_READY_DIR/$fixed_head")"
expect_eq "the receipt is kept by content too" yes "$([ -f "$KC_READY_DIR/tree-$(git -C "$repo" rev-parse "$fixed_head^{tree}")" ] && echo yes || echo no)"
run_git commit -q --amend -m "round 1 fixes, reworded"
amended_head=$(git -C "$repo" rev-parse HEAD)
expect_eq "an amend gives another commit" different "$([ "$amended_head" != "$fixed_head" ] && echo different || echo same)"
expect_eq "with no receipt file of its own" absent "$([ -e "$KC_READY_DIR/$amended_head" ] && echo present || echo absent)"
expect_contains "also for a plain pass check" "rounds=1" "$(cd "$repo" && bash "$scripts/ready-receipt.sh" check "$amended_head" --pass)"
printf 'echo drift\n' >> "$repo/shop/tax.sh"
changed_head=$(commit_all "content changed since")
(cd "$repo" && bash "$scripts/ready-receipt.sh" check "$changed_head" --pass >/dev/null 2>&1) && actual=found || actual=none
expect_eq "changed content finds no receipt" none "$actual"

# A pass on uncommitted work: the record is written for the working tree's content, and the commit
# made afterwards (and an amend of it) is covered.
repo="$work_dir/repo-uncommitted"
git init -q -b main "$repo"
mkdir -p "$repo/shop"
printf '#!/bin/sh\necho base1\n' > "$repo/shop/total.sh"
base=$(commit_all base)
printf 'echo wt1\n' >> "$repo/shop/total.sh"
rm -rf "$KC_SELF_CORRECT_DIR"
mkdir -p "$KC_SELF_CORRECT_DIR"
worktree_tree=$(cd "$repo" && bash "$reviewer_scripts/tree-hash.sh")
printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$worktree_tree" > "$KC_SELF_CORRECT_DIR/$worktree_tree"
uncommitted_head=$(commit_all "the reviewed work")
expect_eq "the commit holds the content the record was written for" "$worktree_tree" "$(git -C "$repo" rev-parse "$uncommitted_head^{tree}")"
NO_SEED=1 expect_write written "the receipt is written for the commit of the recorded content" "$uncommitted_head"
expect_contains "and it is clean" "clean=yes" "$(cat "$KC_READY_DIR/$uncommitted_head")"
run_git commit -q --amend -m "the reviewed work, reworded"
expect_contains "an amend of the reviewed commit keeps its clean receipt, found by content" "clean=yes" "$(cd "$repo" && bash "$scripts/ready-receipt.sh" check "$(git -C "$repo" rev-parse HEAD)" --clean)"
printf 'echo after\n' >> "$repo/shop/total.sh"
later_head=$(commit_all "an edit after the review")
NO_SEED=1 expect_write refused "content edited after the review has no record: refused" "$later_head"
expect_said "it says to review the delta" "kc-process:self-correct"

finish

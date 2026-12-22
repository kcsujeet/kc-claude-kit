#!/usr/bin/env bash
# Tests scripts/next-review.sh with the real round scripts: a change gets one review; a later edit is recorded with
# no round unless it adds a risk (one bug report) or more than 200 non-test lines (a full round); a merge of the
# default branch needs none.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
reviewer="$(dirname "$tests_dir")/../kc-reviewer/scripts"
export KC_SELF_CORRECT_DIR="$work_dir/records"

repo=$work_dir/shop
git init -q -b main "$repo"
mkdir -p "$repo/src" "$repo/tests"
printf 'const a = 1\n' > "$repo/src/cart.ts"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
run_git_in "$repo" switch -q -c sale
printf 'const a = 1\nconst total = a\n' > "$repo/src/cart.ts"

pass=$work_dir/pass
get_next() { (cd "$repo" && bash "$scripts/next-review.sh" --pass "$pass" 2>&1); }
due() { get_next | sed -n 's/^REVIEW=//p'; }
write_record() { last_status=0; last_output=$(cd "$repo" && bash "$scripts/self-correct-record.sh" write --open 0 --pass "$pass" 2>&1) || last_status=$?; }

# run_round <k> <full|bugs> [<since tree>]: gathers, locks, writes clean reports (bugs-1's finding from $finding)
# and closes the round.
finding="- none"
run_round() {
  local round=$pass/round-$1 kind=$2 since=() flags=() name names="bugs-1 bugs-2 rules"
  [ -z "${3:-}" ] || since=(--since-tree "$3")
  if [ "$kind" = bugs ]; then flags=(--bugs); names=bugs-1; fi
  (cd "$repo" && bash "$reviewer/gather-review.sh" --worktree main ${since[@]+"${since[@]}"} --out-dir "$round" > /dev/null)
  mkdir -p "$round/verdicts"
  bash "$reviewer/review-lock.sh" start "$round" "$repo" > /dev/null
  for name in $names; do printf 'REVIEW: %s\nFINDINGS:\n- none\n' "$name" > "$round/verdicts/$name.txt"; done
  printf 'REVIEW: bugs-1\nFINDINGS:\n%s\n' "$finding" > "$round/verdicts/bugs-1.txt"
  (cd "$repo" && bash "$reviewer/check-review-round.sh" ${flags[@]+"${flags[@]}"} "$round" "$repo" > /dev/null)
}

expect_eq "a change with no review yet gets a full one" full "$(due)"
mkdir -p "$pass"
write_record
expect_eq "and no record before it" 1 "$last_status"
expect_contains "it says a review is due" "a review of this content is due: REVIEW=full" "$last_output"

finding='- 🔴 src/cart.ts:2 (correctness): the total ignores the sale. Apply it.'
run_round 1 full
finding="- none"
expect_eq "the reviewed content needs no review" none "$(due)"

# A later fix with no exception: the record is written, no round.
printf 'const a = 1\nconst total = a * sale\n' > "$repo/src/cart.ts"
printf 'check total\n' > "$repo/tests/cart.test.sh"
expect_eq "a small fix needs no round" none "$(due)"
write_record
expect_eq "an edit no fixes.txt line names is refused" 1 "$last_status"
expect_contains "it names the file" "src/cart.ts changed after the review" "$last_output"
printf 'fixed\tsrc/cart.ts:2 the total ignores the sale\ttests/cart.test.sh\tsrc/cart.ts\n' > "$pass/fixes.txt"
write_record
expect_eq "with its line the record is written, with no second round" 0 "$last_status"
expect_contains "and it is clean" "clean=yes" "$last_output"

# A later fix with a risk line: one bug report on that change.
cp "$pass/fixes.txt" "$work_dir/fixes.keep"
mkdir -p "$repo/src/auth"
printf 'allow all\n' > "$repo/src/auth/session.ts"
printf 'mechanical\tsession rule\tsrc/auth/session.ts\n' >> "$pass/fixes.txt"
expect_eq "an edit that adds a risk asks for one bug reviewer" bugs "$(due)"
since_tree=$(get_next | sed -n 's/^since: //p')
write_record
expect_eq "refused until a bug report covers it" 1 "$last_status"
expect_contains "it says which review" "REVIEW=bugs" "$last_output"
run_round 2 bugs "$since_tree"
expect_eq "one bug report covers it" none "$(due)"
write_record
expect_eq "and the record is written" 0 "$last_status"

# The pass folder is gone: the branch's last record says what was reviewed.
pass=$work_dir/pass-later
mkdir -p "$pass"
expect_eq "with the pass folder gone, the record still says the content was reviewed" none "$(due)"
printf 'const b = 2\n' >> "$repo/src/cart.ts"
printf 'mechanical\tadd b\tsrc/cart.ts\n' > "$pass/fixes.txt"
write_record
expect_eq "a later edit is recorded from the record alone" 0 "$last_status"
mv "$KC_SELF_CORRECT_DIR" "$work_dir/records.away"
expect_eq "with no record either, a full review" full "$(due)"
mv "$work_dir/records.away" "$KC_SELF_CORRECT_DIR"

# A later fix of 201 lines of code: a full round on that change. Test and document lines never count.
seq 1 300 > "$repo/tests/many.test.sh"
expect_eq "test lines do not count" none "$(due)"
seq 1 300 > "$repo/guide.md"
expect_eq "a document's lines do not count" none "$(due)"
seq 1 201 > "$repo/src/rows.txt"
printf 'mechanical\trows\tsrc/rows.txt,tests/many.test.sh,guide.md\n' >> "$pass/fixes.txt"
expect_eq "201 added lines ask for a full review" full "$(due)"
since_tree=$(get_next | sed -n 's/^since: //p')
write_record
expect_eq "refused until a full round covers it" 1 "$last_status"
run_round 1 bugs "$since_tree"
expect_eq "one bug report is not enough" full "$(due)"
rm -rf "$pass/round-1"
run_round 1 full "$since_tree"
write_record
expect_eq "a full round covers it" 0 "$last_status"

# A merge of the default branch: no round, nothing to name.
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m work
run_git_in "$repo" switch -q main
mkdir -p "$repo/src/auth"
seq 1 500 > "$repo/src/auth/other.ts"
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m "main work"
run_git_in "$repo" switch -q sale
run_git_in "$repo" merge -q --no-edit main
expect_eq "a merge of the default branch needs no review" none "$(due)"
write_record
expect_eq "and is recorded with no new line" 0 "$last_status"

# Fixing what a round itself reported asks for no further bug reviewer; an edit made for anything else does.
repo=$work_dir/accounts
pass=$work_dir/accounts-pass
git init -q -b main "$repo"
mkdir -p "$repo/src/auth" "$repo/tests" "$pass"
printf 'deny all\n' > "$repo/src/auth/session.ts"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
run_git_in "$repo" switch -q -c owners
printf 'allow all\n' > "$repo/src/auth/session.ts"
finding='- 🔴 src/auth/session.ts:1 (security): anyone is allowed. Check the owner.'
: > "$pass/fixes.txt"
run_round 1 full
printf 'allow owner\n' > "$repo/src/auth/session.ts"
printf 'check owner\n' > "$repo/tests/session.test.sh"
printf 'fixed\tsrc/auth/session.ts:1 anyone is allowed\ttests/session.test.sh\tsrc/auth/session.ts\n' > "$pass/fixes.txt"
expect_eq "a risky fix of the round's own finding needs no round" none "$(due)"
printf 'mechanical\tthe reviewer asked for a log line\tsrc/auth/session.ts\n' >> "$pass/fixes.txt"
expect_eq "the same file also named for a later comment does" bugs "$(due)"
since_tree=$(get_next | sed -n 's/^since: //p')
finding='- 🔴 src/auth/session.ts:1 (security): admins are refused. Allow them.'
run_round 2 bugs "$since_tree"
printf 'allow owner and admin\n' > "$repo/src/auth/session.ts"
printf 'check admin\n' >> "$repo/tests/session.test.sh"
printf 'fixed\tsrc/auth/session.ts:1 admins are refused\ttests/session.test.sh\tsrc/auth/session.ts\n' >> "$pass/fixes.txt"
expect_eq "the fix of a bug round's finding needs none, the comment it reviewed notwithstanding" none "$(due)"
write_record
expect_eq "and is recorded" 0 "$last_status"
printf 'allow everyone\n' > "$repo/src/auth/session.ts"
rm "$pass/fixes.txt"
expect_eq "a risky edit no line names asks for one" bugs "$(due)"
expect_eq "from a subfolder too" bugs "$(cd "$repo/src" && bash "$scripts/next-review.sh" --pass "$pass" | sed -n 's/^REVIEW=//p')"
mkdir -p "$pass/round-3/verdicts"
printf 'REVIEW: bugs-1\nFINDINGS:\n- 🔴 src/auth/session.ts:1 (security): everyone gets in. Deny.\n' > "$pass/round-3/verdicts/bugs-1.txt"
printf 'mechanical\teveryone gets in\tsrc/auth/session.ts\n' > "$pass/fixes.txt"
expect_eq "a finding of a round that never closed is no reported finding" bugs "$(due)"
rm -rf "$pass/round-3" "$pass/fixes.txt"

# Changes with no +/- lines are edits too: a binary file, a mode, an empty file. And a subfolder hides none.
repo=$work_dir/assets
pass=$work_dir/assets-pass
git init -q -b main "$repo"
mkdir -p "$repo/img" "$pass"
printf '\000one' > "$repo/img/logo.bin"
printf 'echo hi\n' > "$repo/img/run.sh"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
run_git_in "$repo" switch -q -c assets
printf '\000two' > "$repo/img/logo.bin"
printf 'echo hello\n' > "$repo/img/run.sh"
finding="- none"
run_round 1 full
write_record
expect_eq "the reviewed binary and script are recorded" 0 "$last_status"
printf '\000three' > "$repo/img/logo.bin"
write_record
expect_contains "a binary changed after the review is an edit" "img/logo.bin changed after the review" "$last_output"
printf '\000two' > "$repo/img/logo.bin"
chmod +x "$repo/img/run.sh"
: > "$repo/img/empty"
write_record
expect_contains "so is a mode" "img/run.sh changed after the review" "$last_output"
expect_contains "and an empty file" "img/empty changed after the review" "$last_output"
chmod -x "$repo/img/run.sh"
rm "$repo/img/empty"
printf 'echo bye\n' > "$repo/img/run.sh"
last_output=$(cd "$repo/img" && bash "$scripts/self-correct-record.sh" write --open 0 --pass "$pass" 2>&1) || true
expect_contains "an edit seen from a subfolder" "img/run.sh changed after the review" "$last_output"

# A record speaks only for the branch it was written on: not for a later branch of that name, nor for the default one.
printf 'echo hello\n' > "$repo/img/run.sh"
pass=$work_dir/assets-empty
mkdir -p "$pass"
expect_eq "the branch's record says it was reviewed" none "$(due)"
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m work
run_git_in "$repo" switch -q main
run_git_in "$repo" branch -q -D assets
GIT_COMMITTER_DATE='@4000000000 +0000' git -C "$repo" switch -q -c assets
printf 'echo new work\n' > "$repo/img/run.sh"
expect_eq "a branch that reuses the name has no review" full "$(due)"
run_git_in "$repo" switch -q main
for record in "$KC_SELF_CORRECT_DIR"/*; do sed -i.bak 's/^branch=.*/branch=main/' "$record"; rm "$record.bak"; done
expect_eq "nor does the default branch" full "$(due)"

finish

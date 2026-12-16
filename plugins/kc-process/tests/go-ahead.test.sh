#!/usr/bin/env bash
# Tests scripts/go-ahead.sh: the change is not shown to the person while the commit, the push or the pull request
# would be refused; their one typed yes then covers all three, for the content they saw, and never a merge.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
require_jq
scripts="$(dirname "$tests_dir")/scripts"
tree_hash="$tests_dir/../../kc-reviewer/scripts/tree-hash.sh"
export KC_SELF_CORRECT_DIR="$work_dir/records" KC_READY_DIR="$work_dir/receipts" KC_PASS_ROOT="$work_dir/passes"
mkdir -p "$KC_SELF_CORRECT_DIR" "$KC_READY_DIR" "$KC_PASS_ROOT" "$work_dir/gh"
use_gh_fixtures "$work_dir/gh"
# How many pull requests gh finds open for the branch.
set_open_pull_requests() { printf '%s\n' "$1" > "$work_dir/gh/open.json"; printf 'pr list --head sale-badge --state open --json number\topen.json\n' > "$work_dir/gh/routes.tsv"; }
set_open_pull_requests '[]'

repo="$work_dir/repo"
git init -q -b main "$repo"
git init -q --bare "$repo.git"
git -C "$repo" remote add origin "$repo.git"
mkdir -p "$repo/.claude"
echo 'total=1' > "$repo/cart.sh"
printf '# what CI runs\ntest -f cart.sh\n' > "$repo/.claude/ci-commands"
printf '! grep -l FORBIDDEN\n' > "$repo/.claude/lint-command"
printf -- '---\npublic: true\n---\n' > "$repo/.claude/hand-off-checklist.md"
export KC_CLIENT_TERMS="$work_dir/terms.txt"
echo 'Harbour Books' > "$KC_CLIENT_TERMS"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
git -C "$repo" push -q origin main
run_git_in "$repo" checkout -q -b sale-badge
echo 'total=2' > "$repo/cart.sh"
get_current_time() { date -u +%Y-%m-%dT%H:%M:%S.000Z; }
# The plan the person approved for this branch; the commit guard asks for it.
transcript="$work_dir/session.jsonl"
{ typed_entry_at "$(get_current_time)" "add a sale badge"; typed_entry_at "$(get_current_time)" "yes, build it"; } > "$transcript"
plan=$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-shape/sale-badge.md)
mkdir -p "$(dirname "$plan")"
printf '%s\n' '- [x] §SH17 approval: "yes, build it"' '- path: cart.sh' '- step review: 1 | reason: one script' '- step walk: skip | reason: no screen' '- step video: skip | reason: no screen' '- step rework: skip | reason: none' > "$plan"

last_status=0
run_show() { last_status=0; last_output=$(bash "$scripts/go-ahead.sh" show --dir "$repo" --transcript "$transcript" 2>&1) || last_status=$?; }
run_ship() { last_status=0; last_output=$(bash "$scripts/go-ahead.sh" ship --dir "$repo" --transcript "$transcript" --words "$1" 2>&1) || last_status=$?; }
add_typed_message() { typed_entry "$1" >> "$transcript"; }
record_clean() { local tree; tree=$(cd "$repo" && bash "$tree_hash"); printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"; }

run_show
expect_eq "§DT15 not shown while the commit would be refused" 1 "$last_status"
expect_contains "§DT15 every problem is in one message: the review" "no clean kc-process:self-correct record" "$last_output"
expect_contains "§DT15 the pull request's text" "text is not written" "$last_output"
expect_contains "§DT15 and the checks CI runs" "not passed on this content" "$last_output"
run_ship "yes, build it"
expect_contains "§DT15 nothing ships before it was shown" "was not shown yet" "$last_output"

record_clean
text_file=$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-pr/sale-badge.md)
mkdir -p "$(dirname "$text_file")"
printf 'Show a sale badge\n\nThe cart shows which items are on sale.\n' > "$text_file"
(cd "$repo" && bash "$scripts/run-once.sh" bash -c 'test -f cart.sh')
sleep 1 # the yes above is older than the showing below
run_show
expect_eq "§DT15 shown once nothing would stop it" 0 "$last_status"
expect_contains "§DT15 with what changed" "cart.sh" "$last_output"
expect_contains "§DT15 and the text of the pull request" "which items are on sale" "$last_output"

run_ship "yes, build it"
expect_contains "§DT16 a yes typed before it was shown is not one to it" "is not the whole of a message the person typed after" "$last_output"
relayed_entry "yes, ship it" >> "$transcript"
run_ship "yes, ship it"
expect_eq "§DT16 a yes another session passed on is refused" 1 "$last_status"
for answer in "looks good but change the colour" "should we commit this?" "don't push yet" "what is left"; do
  add_typed_message "$answer"
  run_ship "$answer"
  expect_contains "§DT16 not a plain yes: $answer" "is not a plain yes" "$last_output"
done
add_typed_message "Looks good, go ahead"
run_ship "looks good, go ahead"
expect_eq "§DT16 one typed yes is accepted" 0 "$last_status"
expect_eq "§DT16 and covers the commit, the push and the pull request, in order, never a merge" "git add|git commit|bash|git push|gh pr" "$(sed -E 's/^(bash) .*/\1/; s/^(git|gh) ([a-z]+) .*/\1 \2/' <<< "$last_output" | paste -sd '|' -)"
expect_not_contains "§DT16 no merge among them" "merge" "$last_output"
expect_hook_verdict "$scripts/guard-commit-record.sh" allow "§DT16 the commit passes its guard with no more words" "git add -A && git commit -m badge" "$repo" "$transcript"

echo 'total=3' > "$repo/cart.sh"
run_ship "looks good, go ahead"
expect_contains "§DT16 a yes does not cover content changed since" "changed since the person saw it" "$last_output"

run_git_in "$repo" stash -q
run_git_in "$repo" checkout -q main
run_git_in "$repo" commit -q --allow-empty -m "someone else's work"
git -C "$repo" push -q origin main
run_git_in "$repo" checkout -q sale-badge
run_git_in "$repo" stash pop -q
run_show
expect_contains "§DT15 the default branch is merged in before it is shown" "has commits this branch lacks" "$last_output"

# What the push asks is asked before they look too.
run_git_in "$repo" merge -q --autostash origin/main
pass_checks() { record_clean; (cd "$repo" && bash "$scripts/run-once.sh" bash -c 'test -f cart.sh' > /dev/null); }
echo 'total=4 # FORBIDDEN for Harbour Books' > "$repo/cart.sh"
pass_checks
run_show
expect_contains "§DT15 lint fails on the changed files" "lint fails" "$last_output"
expect_contains "§DT15 a private term in a public repo" "private terms in a public repo" "$last_output"
echo 'total=4' > "$repo/cart.sh"
pass_checks

run_git_in "$repo" checkout -q --detach
run_show
expect_contains "§DT15 work on no branch is not shown" "not on a branch of its own" "$last_output"
run_git_in "$repo" checkout -q sale-badge
printf 'Show a sale badge\n\n%s\n' "$(for line in $(seq 20); do echo "- badge $line"; done)" > "$text_file"
run_show
expect_contains "§DT15 what is wrong with the text is named" "the pull request's text:" "$last_output"
printf 'Show a sale badge\n\nThe cart shows which items are on sale.\n' > "$text_file"

# What cannot be read is a problem, never a pass.
: > "$work_dir/gh/routes.tsv"
run_show
expect_contains "§DT15 gh that does not answer is a problem" "gh could not say" "$last_output"
set_open_pull_requests '[]'
git -C "$repo" remote set-url origin "$work_dir/gone.git"
run_show
expect_contains "§DT15 a remote that does not answer is a problem" "could not be fetched" "$last_output"
expect_contains "§DT15 and so is not knowing whether the branch was pushed" "whether the branch was pushed is not known" "$last_output"
git -C "$repo" remote set-url origin "$repo.git"

# approve: shows the change and types a yes to it.
approve() { run_show; expect_eq "§DT15 shown: $1" 0 "$last_status"; sleep 1; add_typed_message "yes, $1"; run_ship "yes, $1"; }
get_commands() { sed -E 's/^(bash) .*/\1/; s/^(git commit|git push|gh pr) .*/\1/' <<< "$last_output" | paste -sd '|' -; }
git -C "$repo" remote set-url origin "$repo.git"
approve "to the remote check"
git -C "$repo" remote set-url origin "$work_dir/gone.git"
run_ship "yes, to the remote check"
expect_contains "§DT16 nothing is printed while the remote cannot be read" "remote could not be read" "$last_output"
git -C "$repo" remote set-url origin "$repo.git"
last_status=0
last_output=$(bash "$scripts/go-ahead.sh" ship --dir "$repo" --transcript "$work_dir/none.jsonl" --words "yes" 2>&1) || last_status=$?
expect_contains "§DT16 a transcript that cannot be read is named as such" "transcript cannot be read" "$last_output"

run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m badge
approve "committed already"
expect_eq "§DT16 nothing is committed twice" "bash|git push|gh pr" "$(get_commands)"
git -C "$repo" push -q origin sale-badge
approve "pushed already"
expect_eq "§DT16 a pushed branch with no pull request still gets one" "bash|git push|gh pr" "$(get_commands)"
set_open_pull_requests '[{"number":7}]'
rm "$text_file"
echo 'total=5' > "$repo/cart.sh"
(cd "$repo" && bash "$scripts/run-once.sh" bash -c 'test -f cart.sh' > /dev/null)
run_show
expect_contains "§DT15 a later push needs a record of the new content" "this content has no clean" "$last_output"
record_clean
approve "to the follow-up"
expect_eq "§DT16 a later push to an open pull request is only a commit and a push" "git add -A|git commit|git push" "$(get_commands)"

# A page people see needs a video, recorded after the yes, so it is noted and does not hold the showing.
set_open_pull_requests '[]'
echo '<p>On sale</p>' > "$repo/cart.html"
printf 'Show a sale badge\n\nThe cart shows which items are on sale.\n' > "$text_file"
printf '%s\n' '- path: cart.html' >> "$plan"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m page
pass_checks
run_show
expect_eq "§DT15 a missing video alone does not hold it" 0 "$last_status"
expect_contains "§DT15 it is noted for after the yes" "record the video on this version" "$last_output"

finish

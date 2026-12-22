#!/usr/bin/env bash
# Tests scripts/ship.sh: the commit, push and pull request commands are printed only when nothing would refuse them
# and the queue is empty; no yes is asked for, and a merge is never among them.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
require_jq
scripts="$(dirname "$tests_dir")/scripts"
tree_hash="$tests_dir/../../kc-reviewer/scripts/tree-hash.sh"
export KC_QUEUE_DIR="$work_dir/queue" KC_SELF_CORRECT_DIR="$work_dir/records" KC_READY_DIR="$work_dir/receipts" KC_PASS_ROOT="$work_dir/passes"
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
# The plan the person approved for this branch; the first push asks for it.
transcript="$work_dir/session.jsonl"
{ typed_entry_at "$(get_current_time)" "add a sale badge"; typed_entry_at "$(get_current_time)" "yes, build it"; } > "$transcript"
plan=$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-shape/sale-badge.md)
mkdir -p "$(dirname "$plan")"
printf '%s\n' '- [x] §SH17 approval: "yes, build it"' '- path: cart.sh' '- step review: 1 | reason: one script' '- step qa: skip | reason: no screen' '- step video: skip | reason: no screen' '- step rework: skip | reason: none' > "$plan"

last_status=0
run_ship() { last_status=0; last_output=$(bash "$scripts/ship.sh" --dir "$repo" --transcript "$transcript" "$@" 2>&1) || last_status=$?; }
record_clean() { local tree; tree=$(cd "$repo" && bash "$tree_hash"); printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"; }

get_commands() { grep -v '^#' <<< "$last_output" | sed -E 's/^(bash) .*/\1/; s/^(git|gh) ([a-z]+) .*/\1 \2/' | paste -sd '|' -; }

run_ship
expect_eq "nothing ships while a push would be refused" 1 "$last_status"
expect_contains "every problem is in one message: the review" "no clean kc-process:self-correct record" "$last_output"
expect_contains "the pull request's text" "text is not written" "$last_output"
expect_contains "and the checks CI runs" "not passed on this content" "$last_output"

record_clean
text_file=$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-pr/sale-badge.md)
mkdir -p "$(dirname "$text_file")"
printf 'Show a sale badge\n\nThe cart shows which items are on sale.\n' > "$text_file"
(cd "$repo" && bash "$scripts/run-once.sh" bash -c 'test -f cart.sh')
typed_entry "make the badge green" >> "$transcript"
run_ship
expect_contains "a queued item holds it" "make the badge green" "$last_output"
printf '%s\tanswered\tit stays red\n' "$(bash "$scripts/feedback-queue.sh" list --transcript "$transcript" --dir "$repo" | cut -f1)" \
  | bash "$scripts/feedback-queue.sh" settle --transcript "$transcript"
run_ship
expect_eq "with nothing left it ships, with no yes asked" 0 "$last_status"
expect_eq "the commit, the receipt, the push and the pull request, in order" "git add|git commit|bash|git push|gh pr" "$(get_commands)"
expect_contains "the receipt is one call" "--verdicts" "$last_output"
expect_contains "a first push names its remote and branch" "git push -u origin sale-badge" "$last_output"
expect_not_contains "no merge among them" "merge" "$last_output"
expect_hook_verdict "$scripts/guard-prose-rule.sh" allow "the commit passes its guard with no more words" "git add -A && git commit -m badge" "$repo" "$transcript"

# A session that may not write the git folder keeps the text elsewhere and names it.
mv "$text_file" "$work_dir/text.md"
run_ship
expect_contains "with no text in the git folder the refusal names the option" "--text <file>" "$last_output"
run_ship --text "$work_dir/text.md"
expect_eq "a text kept elsewhere ships" 0 "$last_status"
expect_contains "the pull request reads its body from beside it" "--body-file $work_dir/text.md.body" "$last_output"
expect_eq "the body is the text without its title" "The cart shows which items are on sale." "$(cat "$work_dir/text.md.body")"
(cd "$work_dir" && run_ship --text text.md; printf '%s\n' "$last_output") > "$work_dir/relative.txt"
expect_contains "a relative path is printed in full, for a command run elsewhere" "--body-file $(cd "$work_dir" && pwd)/text.md.body" "$(cat "$work_dir/relative.txt")"
# Inside the checkout the commit would take the text, and content nobody reviewed with it.
cp "$work_dir/text.md" "$repo/text.md"
run_ship --text "$repo/text.md"
expect_eq "a text inside the checkout is refused" 1 "$last_status"
expect_contains "it says where to keep it" "keep it outside the checkout" "$last_output"
expect_eq "nothing is written beside it" no "$([ -f "$repo/text.md.body" ] && echo yes || echo no)"
rm "$repo/text.md"
mkdir -p "$repo/tmp"
echo '/tmp/' >> "$repo/.git/info/exclude"
cp "$work_dir/text.md" "$repo/tmp/text.md"
run_ship --text "$repo/tmp/text.md"
expect_eq "a text in an ignored folder ships" 0 "$last_status"
echo '/note.md' >> "$repo/.git/info/exclude"
cp "$work_dir/text.md" "$repo/note.md"
run_ship --text "$repo/note.md"
expect_contains "an ignored text whose body the commit would take is refused" "keep it outside the checkout" "$last_output"
rm "$repo/note.md"
run_ship --text "$work_dir/no-such.md"
expect_eq "a text that is not there is refused" 1 "$last_status"
expect_contains "it names the file asked for" "text is not written: $work_dir/no-such.md" "$last_output"
mv "$work_dir/text.md" "$text_file"

last_status=0
last_output=$(bash "$scripts/ship.sh" --dir "$repo" 2>&1) || last_status=$?
expect_eq "--transcript is required" 2 "$last_status"

run_git_in "$repo" stash -q
run_git_in "$repo" checkout -q main
run_git_in "$repo" commit -q --allow-empty -m "someone else's work"
git -C "$repo" push -q origin main
run_git_in "$repo" checkout -q sale-badge
run_git_in "$repo" stash pop -q
run_ship
expect_contains "the default branch is merged in first" "has commits this branch lacks" "$last_output"

run_git_in "$repo" merge -q --autostash origin/main
pass_checks() { record_clean; (cd "$repo" && bash "$scripts/run-once.sh" bash -c 'test -f cart.sh' > /dev/null); }
echo 'total=4 # FORBIDDEN for Harbour Books' > "$repo/cart.sh"
pass_checks
run_ship
expect_contains "lint fails on the changed files" "lint fails" "$last_output"
expect_contains "a private term in a public repo" "private terms in a public repo" "$last_output"
echo 'total=4' > "$repo/cart.sh"
pass_checks

run_git_in "$repo" checkout -q --detach
run_ship
expect_contains "work on no branch does not ship" "not on a branch of its own" "$last_output"
run_git_in "$repo" checkout -q sale-badge
printf 'Show a sale badge\n\n%s\n' "$(for line in $(seq 20); do echo "- badge $line"; done)" > "$text_file"
run_ship
expect_contains "what is wrong with the text is named" "the pull request's text:" "$last_output"
printf 'Show a sale badge\n\nThe cart shows which items are on sale.\n' > "$text_file"

# What cannot be read is a problem, never a pass.
: > "$work_dir/gh/routes.tsv"
run_ship
expect_contains "gh that does not answer is a problem" "gh could not say" "$last_output"
set_open_pull_requests '[]'
git -C "$repo" remote set-url origin "$work_dir/gone.git"
run_ship
expect_contains "a remote that does not answer is a problem" "could not be fetched" "$last_output"
expect_contains "and so is not knowing whether the branch was pushed" "whether the branch was pushed is not known" "$last_output"
git -C "$repo" remote set-url origin "$repo.git"

run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m badge
run_ship
expect_eq "nothing is committed twice" "bash|git push|gh pr" "$(get_commands)"
git -C "$repo" push -q origin sale-badge
run_ship
expect_eq "a pushed branch with no pull request still gets one" "bash|git push|gh pr" "$(get_commands)"
expect_not_contains "a later push needs no branch named" "git push -u" "$last_output"
set_open_pull_requests '[{"number":7}]'
rm "$text_file"
echo 'total=5' > "$repo/cart.sh"
(cd "$repo" && bash "$scripts/run-once.sh" bash -c 'test -f cart.sh' > /dev/null)
run_ship
expect_contains "a later push needs a record of the new content" "this content has no clean" "$last_output"
record_clean
run_ship
expect_eq "a later push to an open pull request is only a commit and a push" "git add|git commit|git push" "$(get_commands)"

# A page people see needs a video, recorded on the committed version, so it is noted and does not hold the commands.
set_open_pull_requests '[]'
echo '<p>On sale</p>' > "$repo/cart.html"
printf 'Show a sale badge\n\nThe cart shows which items are on sale.\n' > "$text_file"
printf '%s\n' '- path: cart.html' >> "$plan"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m page
pass_checks
run_ship
expect_eq "a missing video alone does not hold it" 0 "$last_status"
expect_contains "it is noted" "record the video" "$last_output"

finish

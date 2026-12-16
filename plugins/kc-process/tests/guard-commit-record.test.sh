#!/usr/bin/env bash
# Tests scripts/guard-commit-record.sh (§H11, the commit end of it): a `git commit` of a branch the
# remote does not have yet is blocked until the content it would create (the staged tree; the tree of
# tracked changes too for -a; paths as the working tree has them; an earlier `git add` replayed) has a
# clean kc-process:self-correct record. Real repos in a temp folder, a bare repo as the remote, records
# written by hand under KC_SELF_CORRECT_DIR. Each case runs twice, once with jq and once through the
# sed fallback.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
# shellcheck source=lib/process-plan.sh
. "$tests_dir/lib/process-plan.sh"
require_jq
export KC_SELF_CORRECT_DIR="$work_dir/self-correct" KC_READY_DIR="$work_dir/ready"
mkdir -p "$KC_SELF_CORRECT_DIR" "$KC_READY_DIR"

# Every case runs with a transcript in which the person approved the branch's plan (approve_branch_plan), so the
# last-net check on unapproved work passes; the cases for that check remove the plan.
default_transcript="$work_dir/default-transcript.jsonl"
approve_branch_plan() { write_approved_plan "$1" "$default_transcript" "orders shop refunds" review 1; }
verdict() { expect_hook_verdict "$scripts/guard-commit-record.sh" "$1" "$2" "$3" "$4" "${5:-$default_transcript}"; }
# write_record <tree> [yes|no]: a self-correct record for a tree, clean unless told otherwise.
write_record() { printf 'tree=%s\nrounds=1\nopen=0\nclean=%s\n' "$1" "${2:-yes}" > "$KC_SELF_CORRECT_DIR/$1"; }
clear_records() { rm -f "${KC_SELF_CORRECT_DIR:?}"/* "${KC_READY_DIR:?}"/*; }
# staged_tree: the tree of what is staged in the repo now.
staged_tree() { git -C "$repo" write-tree; }
# all_tree: the tree `git commit -a` would create: tracked changes added to a copy of the index.
all_tree() {
  local index="$work_dir/all-index"
  cp "$repo/.git/index" "$index"
  GIT_INDEX_FILE=$index git -C "$repo" add -u
  GIT_INDEX_FILE=$index git -C "$repo" write-tree
}
reset_repo() { git -C "$repo" reset -q --hard HEAD; git -C "$repo" clean -qfd; clear_records; }

git init -q --bare -b main "$work_dir/origin.git"
repo="$work_dir/repo"
git init -q -b main "$repo"
git -C "$repo" remote add origin "$work_dir/origin.git"
printf 'storefront\n' > "$repo/shop.txt"
printf 'orders\n' > "$repo/orders.txt"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
run_git_in "$repo" push -q origin main
git -C "$repo" remote set-head origin main >/dev/null
run_git_in "$repo" checkout -q -b abc-1-feature
approve_branch_plan "$repo"

# Blocked: a staged change, no record, the branch is not on the remote.
echo 'one more order' >> "$repo/orders.txt"
run_git_in "$repo" add orders.txt
tree=$(staged_tree)
verdict deny "blocked: staged change, no record, branch not on the remote" "git commit -m x" "$repo"
expect_contains "the block names /kc-process:self-correct" "/kc-process:self-correct" "$last_hook_output"
expect_contains "the block names the tree" "$tree" "$last_hook_output"
verdict deny "blocked: git commit --amend with a staged change" "git commit --amend -m x" "$repo"
verdict deny "blocked: git -C <dir> commit from another directory" "git -C $repo commit -m x" "$work_dir"
verdict deny "blocked: cd <dir> && git commit" "cd $repo && git commit -m x" "$work_dir"
verdict deny "blocked: a chain before the commit" "git status && git commit -m x" "$repo"
verdict deny "blocked: a message that quotes the skip token skips nothing" "git commit -m 'KC_READY_SKIP=1'" "$repo"
verdict deny "blocked: a commit whose message says git push" "git commit -m 'git push'" "$repo"
# The person's approved plan decides the review pass for the branch: review 0 skips the record, 1 keeps it.
plan_transcript="$work_dir/plan-transcript.jsonl"
write_approved_plan "$repo" "$plan_transcript" orders review 0
expect_hook_verdict "$scripts/guard-commit-record.sh" allow "allowed: the approved plan's review 0 skips the record" "git commit -m x" "$repo" "$plan_transcript"
expect_hook_verdict "$scripts/guard-commit-record.sh" allow "allowed: the plan read is that of the repo a cd enters" "cd $repo && git commit -m x" "$work_dir" "$plan_transcript"
write_approved_plan "$repo" "$plan_transcript" orders review 1
expect_hook_verdict "$scripts/guard-commit-record.sh" deny "blocked: the approved plan's review 1 still needs the record" "git commit -m x" "$repo" "$plan_transcript"
approve_branch_plan "$repo"

# A clean record for the staged tree passes; one that is not clean blocks.
write_record "$tree" no
verdict deny "blocked: the record for the tree is not clean" "git commit -m x" "$repo"
write_record "$tree"
verdict allow "allowed: a clean record for the staged tree" "git commit -m x" "$repo"
verdict allow "allowed: a clean record for the staged tree, amend" "git commit --amend -m x" "$repo"
echo 'unstaged edit' >> "$repo/shop.txt"
verdict allow "allowed: a clean record for the staged tree, other edits left unstaged" "git commit -m x" "$repo"
reset_repo
echo 'one more order' >> "$repo/orders.txt"
run_git_in "$repo" add orders.txt

# The skip token, from the person's words.
verdict allow "allowed: KC_READY_SKIP=1" "KC_READY_SKIP=1 git commit -m x" "$repo"
verdict deny "blocked: KC_READY_SKIP=1 records nothing, the next commit needs it again" "git commit -m x" "$repo"
verdict allow "allowed: KC_READY_SKIP=branch" "KC_READY_SKIP=branch git commit -m x" "$repo"
verdict allow "allowed: later commits of the branch after KC_READY_SKIP=branch" "git commit -m again" "$repo"
rm -f "${KC_READY_DIR:?}"/*
verdict deny "blocked: the branch skip file is gone" "git commit -m x" "$repo"

# -a / -am uses the tree of tracked changes too; paths use the working tree.
echo 'unstaged edit' >> "$repo/shop.txt"
staged=$(staged_tree)
all=$(all_tree)
expect_eq "the -a tree differs from the staged one" "yes" "$([ "$staged" != "$all" ] && echo yes || echo no)"
write_record "$staged"
verdict allow "allowed: plain commit, the record is for the staged tree" "git commit -m x" "$repo"
verdict deny "blocked: -am reads the tracked edit, the record is for the staged tree only" "git commit -am x" "$repo"
verdict deny "blocked: --all, the same" "git commit --all -m x" "$repo"
clear_records
write_record "$all"
verdict allow "allowed: -am, the record is for the would-be tree" "git commit -am x" "$repo"
verdict deny "blocked: plain commit, the record is for the -a tree and not the staged one" "git commit -m x" "$repo"
reset_repo

# The last net: a commit that holds changes on a branch with no approved plan came past the edit guards (a script wrote
# it), so it is refused whatever the record says, with the files listed; the commit step's version bump is no change.
reset_repo
echo 'one more order' >> "$repo/orders.txt"
run_git_in "$repo" add orders.txt
write_record "$(staged_tree)"
rm -rf "$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-shape)"
verdict deny "blocked: a clean record does not help a commit on a branch with no approved plan" "git commit -m x" "$repo"
expect_contains "the block lists the file the commit holds" "orders.txt" "$last_hook_output"
expect_contains "the block says to explain to the person" "Tell the person how each file changed" "$last_hook_output"
expect_contains "the block says other routes are caught" "Don't work around this. Any other route is caught." "$last_hook_output"
approve_branch_plan "$repo"
verdict allow "allowed: the same commit once the plan is approved" "git commit -m x" "$repo"
reset_repo
echo 'elsewhere' > "$repo/elsewhere.txt"
run_git_in "$repo" add elsewhere.txt
write_record "$(staged_tree)"
verdict deny "blocked: a file outside the approved paths (the plan grew)" "git commit -m x" "$repo"
reset_repo
mkdir -p "$repo/plugins/p/.claude-plugin"
echo '{"version": "1.0.1"}' > "$repo/plugins/p/.claude-plugin/plugin.json"
run_git_in "$repo" add plugins
write_record "$(staged_tree)"
rm -rf "$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-shape)"
verdict allow "allowed: a version bump alone is not a change without a plan" "git commit -m x" "$repo"
approve_branch_plan "$repo"
reset_repo

# Staging in the same command is replayed on a copy of the index; the real one is not touched.
echo 'a new line' >> "$repo/shop.txt"
echo 'a new file' > "$repo/refunds.txt"
verdict allow "allowed: nothing staged and no path, nothing to commit" "git commit -m x" "$repo"
index_before=$(git -C "$repo" ls-files --stage | shasum)
verdict deny "blocked: git add -A && git commit, no record" "git add -A && git commit -m x" "$repo"
expect_eq "the guard left the real index alone" "$index_before" "$(git -C "$repo" ls-files --stage | shasum)"
run_git_in "$repo" add -A
add_tree=$(staged_tree)
run_git_in "$repo" reset -q
write_record "$add_tree"
verdict allow "allowed: git add -A && git commit, a clean record for the added tree" "git add -A && git commit -m x" "$repo"
verdict allow "allowed: cd <dir> && git add -A && git commit" "cd $repo && git add -A && git commit -m x" "$work_dir"
verdict deny "blocked: git add of one file, the record is for the other tree" "git add shop.txt && git commit -m x" "$repo"
verdict deny "blocked: git commit <path> commits the path as the working tree has it" "git commit shop.txt -m x" "$repo"
reset_repo

# Allowed with no record: a preview, no repo, an unjudgeable chain, the branch on the remote, a detached
# HEAD, the default branch, nothing staged. Blocked again once the remote lacks the branch.
echo 'one more order' >> "$repo/orders.txt"
run_git_in "$repo" add orders.txt
verdict allow "allowed: git commit --dry-run" "git commit --dry-run -m x" "$repo"
verdict allow "allowed: not a commit" "git status" "$repo"
verdict allow "allowed: a command outside a git repo" "git commit -m x" "$work_dir"
verdict allow "allowed: a build step runs before the staging, so what is committed is unknown" "./build.sh; git add -A && git commit -m x" "$repo"
run_git_in "$repo" push -q origin abc-1-feature
verdict allow "allowed: the branch is on the remote (the push guard covers later work)" "git commit -m x" "$repo"
run_git_in "$repo" push -q origin --delete abc-1-feature
verdict deny "blocked: the same commit once the remote lacks the branch" "git commit -m x" "$repo"
git -C "$repo" remote set-url origin "$work_dir/gone.git"
verdict allow "allowed: the remote does not answer, so whether the branch is on it is unknown" "git commit -m x" "$repo"
git -C "$repo" remote set-url origin "$work_dir/origin.git"
run_git_in "$repo" checkout -q --detach
verdict allow "allowed: a detached HEAD" "git commit -m x" "$repo"
run_git_in "$repo" checkout -q main
verdict allow "allowed: the default branch" "git commit -m x" "$repo"
run_git_in "$repo" checkout -q abc-1-feature
run_git_in "$repo" reset -q
verdict allow "allowed: no staged change" "git commit -m x" "$repo"
reset_repo

# A repository with no commit yet is judged on its staged tree against the empty tree.
unborn="$work_dir/unborn"
git init -q -b feature "$unborn"
git -C "$unborn" remote add origin "$work_dir/origin.git"
approve_branch_plan "$unborn"
echo 'first order' > "$unborn/orders.txt"
run_git_in "$unborn" add orders.txt
verdict deny "blocked: the first commit of a repo with no commit yet, no record" "git commit -m x" "$unborn"
run_git_in "$unborn" rm -q --cached orders.txt
verdict allow "allowed: nothing staged in a repo with no commit yet" "git commit -m x" "$unborn"
run_git_in "$unborn" add orders.txt
write_record "$(git -C "$unborn" write-tree)"
verdict allow "allowed: the same with a clean record" "git commit -m x" "$unborn"
clear_records

# The default branch is never blocked, even when the remote lacks it (a new repo, nothing pushed yet).
fresh="$work_dir/fresh"
git init -q --bare -b main "$work_dir/fresh-origin.git"
git init -q -b main "$fresh"
git -C "$fresh" remote add origin "$work_dir/fresh-origin.git"
echo 'first order' > "$fresh/orders.txt"
run_git_in "$fresh" add orders.txt
verdict allow "allowed: the default branch (main by name), the remote lacks it" "git commit -m x" "$fresh"
run_git_in "$fresh" checkout -q -b abc-2-feature
approve_branch_plan "$fresh"
verdict deny "blocked: the same content on a branch the remote lacks" "git commit -m x" "$fresh"

# Concluding a merge of the default branch, as staged, is not this branch's content.
run_git_in "$repo" checkout -q main
echo 'a main change' >> "$repo/shop.txt"
run_git_in "$repo" commit -q -am "main moves"
run_git_in "$repo" push -q origin main
run_git_in "$repo" checkout -q abc-1-feature
echo 'a branch change' >> "$repo/orders.txt"
run_git_in "$repo" commit -q -am "branch moves"
run_git_in "$repo" merge --no-commit --no-ff main >/dev/null 2>&1 || true
verdict allow "allowed: the commit that concludes a merge of the default branch" "git commit -m merge" "$repo"
verdict deny "blocked: the same with -a, which the merge exemption does not cover" "git commit -am merge" "$repo"

finish

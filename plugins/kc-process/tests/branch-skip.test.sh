#!/usr/bin/env bash
# Tests scripts/branch-skip.sh: a skip is recorded once per repository and branch, found by check,
# shared by every worktree of the repository, and not found for another branch or another repository.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
skipper="$(dirname "$tests_dir")/scripts/branch-skip.sh"
export KC_READY_DIR="$work_dir/receipts"

make_repo() {
  git init -q "$1"
  git -C "$1" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m "$2"
}
make_repo "$work_dir/repo-a" a
make_repo "$work_dir/repo-b" b

has_skip() { bash "$skipper" check "$@" > /dev/null 2>&1 && echo yes || echo no; }

expect_eq "no skip is recorded at first" no "$(has_skip feature-x "$work_dir/repo-a")"
bash "$skipper" record feature-x "$work_dir/repo-a"
expect_eq "a recorded skip is found" yes "$(has_skip feature-x "$work_dir/repo-a")"
expect_eq "another branch of the repository has none" no "$(has_skip feature-y "$work_dir/repo-a")"
expect_eq "the same branch name in another repository has none" no "$(has_skip feature-x "$work_dir/repo-b")"
mkdir "$work_dir/repo-a/sub"
expect_eq "a subdirectory of the repository finds it" yes "$(has_skip feature-x "$work_dir/repo-a/sub")"
git -C "$work_dir/repo-a" worktree add -q -b other-branch "$work_dir/repo-a-tree"
expect_eq "a worktree of the repository finds it" yes "$(has_skip feature-x "$work_dir/repo-a-tree")"
expect_contains "the record names the repository and branch" "branch=feature-x" "$(cat "$KC_READY_DIR"/skip-branch-*)"

status=0
bash "$skipper" check feature-x "$work_dir" > /dev/null 2>&1 || status=$?
expect_eq "a directory outside any repository exits 2" 2 "$status"
status=0
bash "$skipper" check > /dev/null 2>&1 || status=$?
expect_eq "no arguments exit 2" 2 "$status"
status=0
bash "$skipper" forget feature-x "$work_dir/repo-a" > /dev/null 2>&1 || status=$?
expect_eq "an unknown action exits 2" 2 "$status"

finish

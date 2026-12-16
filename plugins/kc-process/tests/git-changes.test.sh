#!/usr/bin/env bash
# Tests scripts/lib/git-changes.sh: whether a branch is on its remote is read from the remote it pushes to, and a remote
# that does not answer is never taken for "not there".
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
# shellcheck source=../scripts/lib/git-changes.sh
. "$(dirname "$tests_dir")/scripts/lib/git-changes.sh"
repo="$work_dir/repo"
git init -q -b main "$repo"
run_git_in "$repo" commit -q --allow-empty -m base
for remote in origin fork; do
  git init -q --bare "$work_dir/$remote.git"
  git -C "$repo" remote add "$remote" "$work_dir/$remote.git"
done
run_git_in "$repo" checkout -q -b sale-badge
get_answer() { local status=0; is_branch_on_remote "$repo" sale-badge || status=$?; case "$status" in 0) echo there ;; "$NOT_ON_REMOTE") echo "not there" ;; *) echo unknown ;; esac; }

expect_eq "with nothing set the branch pushes to origin" origin "$(get_push_remote "$repo" sale-badge)"
expect_eq "a branch never pushed is not there" "not there" "$(get_answer)"
git -C "$repo" push -q fork sale-badge
expect_eq "nor is one only another remote has" "not there" "$(get_answer)"
git -C "$repo" config branch.sale-badge.remote origin
git -C "$repo" config branch.sale-badge.pushRemote fork
expect_eq "pushRemote comes before remote" fork "$(get_push_remote "$repo" sale-badge)"
expect_eq "so the branch on it is there" there "$(get_answer)"
git -C "$repo" remote set-url fork "$work_dir/gone.git"
expect_eq "a remote that does not answer leaves it unknown" unknown "$(get_answer)"

finish

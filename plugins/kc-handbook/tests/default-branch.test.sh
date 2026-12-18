#!/usr/bin/env bash
# Tests scripts/lib/default-branch.sh: which ref get_default_branch_ref names, and nothing when there is none.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../scripts/lib/default-branch.sh
. "$(dirname "$tests_dir")/scripts/lib/default-branch.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
failures=0
expect() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else printf 'FAIL %s\n     expected: [%s]\n     got:      [%s]\n' "$1" "$2" "$3"; failures=$((failures + 1)); fi
}
commit_in() { git -C "$1" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m "$2"; }

git init -q -b main "$work_dir/none"
expect "a repository with no commit has no default branch" "" "$(get_default_branch_ref "$work_dir/none")"
expect "a folder that is not a repository has none" "" "$(get_default_branch_ref "$work_dir")"

git init -q -b main "$work_dir/local"
commit_in "$work_dir/local" first
expect "a local main is the default branch" "main" "$(get_default_branch_ref "$work_dir/local")"
git -C "$work_dir/local" branch -m master
expect "a local master is the default branch" "master" "$(get_default_branch_ref "$work_dir/local")"

git init -q -b main "$work_dir/origin"
commit_in "$work_dir/origin" first
git clone -q "$work_dir/origin" "$work_dir/clone"
expect "a clone names origin's branch first" "origin/main" "$(get_default_branch_ref "$work_dir/clone")"
commit_in "$work_dir/clone" "local only"
expect "a local commit on main does not move the default branch off origin/main" "origin/main" "$(get_default_branch_ref "$work_dir/clone")"

echo "$failures failed"
[ "$failures" -eq 0 ]

#!/usr/bin/env bash
# Tests scripts/records-folder.sh: every worktree of a repo gets the same folder, and a folder in no repo gets none.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
records_folder=$(dirname "$tests_dir")/scripts/records-folder.sh
work_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

repo=$work_dir/shop
git init -q -b main "$repo"
git -C "$repo" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
git -C "$repo" worktree add -q "$work_dir/tree" -b other
mkdir "$repo/src" "$work_dir/plain"

expect_eq "from the repo" "$repo/.git/kc-dev" "$(bash "$records_folder" "$repo")"
expect_eq "from a folder in it" "$repo/.git/kc-dev" "$(bash "$records_folder" "$repo/src")"
expect_eq "from a worktree" "$repo/.git/kc-dev" "$(bash "$records_folder" "$work_dir/tree")"
for folder in "$work_dir/plain" "$work_dir/missing" ""; do
  status=0; output=$(GIT_CEILING_DIRECTORIES=$work_dir bash "$records_folder" "$folder") || status=$?
  expect_eq "no repo, no folder: '$folder'" "1 " "$status $output"
done

exit "$failures"

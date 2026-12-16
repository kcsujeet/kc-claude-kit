#!/usr/bin/env bash
# Tests get_commit_diff (scripts/lib/hook-input.sh) on the case a copied index gets wrong: an edit that keeps a file's
# size, made in the second the file was staged. Git finds it only because the index is no older than the file, so the copy
# a guard replays `git add` on must keep the index's time.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
# shellcheck source=../scripts/lib/hook-input.sh
. "$(dirname "$tests_dir")/scripts/lib/hook-input.sh"
repo="$work_dir/repo"
git init -q -b main "$repo"
echo 'price with tax' > "$repo/total.txt"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base

# The same second is what matters, so the case is set up again when a second passed in between.
for _ in 1 2 3 4 5; do
  started=$SECONDS
  echo 'price with tax' > "$repo/total.txt"
  git -C "$repo" add total.txt
  echo 'price less tax' > "$repo/total.txt"
  [ "$SECONDS" -ne "$started" ] || break
done
sleep 1.1
# shellcheck disable=SC2034 # get_commit_diff reads it: the staging before the commit in the same command
CHAIN_STAGING=("$repo"$'\t'"add -A")
expect_contains "a same-size edit made as its file was staged is in the commit's diff" "+price less tax" "$(get_commit_diff "$repo" "" -m change)"
expect_eq "and the repo's own index is untouched" "" "$(git -C "$repo" diff --cached --name-only)"

finish

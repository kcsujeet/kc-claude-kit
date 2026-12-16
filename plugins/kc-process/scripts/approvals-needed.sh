#!/usr/bin/env bash
# Lists every phrase the user must type for the steps still ahead on a branch, so a guard that blocks
# asks for all of them in one message instead of one per block. A guard accepts a phrase typed any time
# on the branch, so the steps then run after that one message.
#
# Usage: approvals-needed.sh [--dir <repo>]
#
# Runs, in check-only mode (KC_CHECK_ONLY=1: a guard's block then lists nothing itself), the guards
# that take typed words, each on the command of a step still ahead, in <repo>:
#   - guard-prose-rule.sh on `git commit` (what is staged): "approve the new rule"
#   - guard-loop-stop.sh on `git commit` (what is staged, inside an open review pass): "approve rework"
#   - guard-merge.sh on `gh pr merge` (the branch's pull request): "approve merge"; before the pull
#     request exists, the same phrase when HEAD has a review receipt that is not clean.
# A guard that would block only for want of Claude's own work (a pass receipt, a checklist) asks no
# phrase and is not listed.
#
# Prints one phrase per line, each once; nothing when no step needs one. Exits 0; 2 on a usage error.
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"
dir=.
case "${1:-}" in
  --dir) [ "$#" -eq 2 ] || { echo "usage: approvals-needed.sh [--dir <repo>]" >&2; exit 2; }; dir=$2 ;;
  "") ;;
  *) echo "usage: approvals-needed.sh [--dir <repo>]" >&2; exit 2 ;;
esac

export KC_CHECK_ONLY=1
# print_phrase <guard>: the words that guard waits for, read from its own APPROVAL_PHRASE.
print_phrase() { sed -n "s/^readonly APPROVAL_PHRASE='\(.*\)'$/\1/p" "$scripts_dir/$1"; }

command -v jq >/dev/null 2>&1 || exit 0
git -C "$dir" rev-parse -q --verify HEAD >/dev/null 2>&1 || exit 0

for commit_guard in guard-prose-rule.sh guard-loop-stop.sh; do
  [ -z "$(get_guard_denial "$commit_guard" "git commit -m check" "$dir")" ] || print_phrase "$commit_guard"
done
head=$(git -C "$dir" rev-parse HEAD)
# has_receipt --pass|--clean: run inside the repo, where a receipt kept by content is found.
has_receipt() { (cd "$dir" && bash "$scripts_dir/ready-receipt.sh" check "$head" "$1") >/dev/null 2>&1; }
if [ -n "$(get_guard_denial guard-merge.sh "gh pr merge --squash" "$dir")" ]; then
  print_phrase guard-merge.sh
elif has_receipt --pass && ! has_receipt --clean; then
  print_phrase guard-merge.sh
fi
exit 0

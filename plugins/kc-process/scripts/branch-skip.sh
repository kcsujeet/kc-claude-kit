#!/usr/bin/env bash
# A skip of the review pass the user gave for one branch, recorded once so that later pushes and
# hand-offs of that branch need not repeat KC_READY_SKIP=1. guard-hand-off.sh records it when a
# command carries KC_READY_SKIP=branch (only after the user said to skip the pass for that branch's
# PRs, "for these PRs" or the like) and honours it on every later push or hand-off of the branch.
#
# Usage: branch-skip.sh record <branch> [<dir>]
#        branch-skip.sh check <branch> [<dir>]
#   <dir>  any directory of the repository the branch is in (default: the current one); a skip is
#          kept per repository and branch, so another repository's branch of the same name is not
#          skipped, and every worktree of one repository shares it.
# One file per repository and branch under ${KC_READY_DIR:-$HOME/.claude/kc-ready-for-human-review},
# named skip-branch-<hash>. Exits 0 on a recorded skip (check) or a recorded one (record), 1 when
# check finds none, 2 on a usage error or a directory that is not in a git repository.
set -euo pipefail

script_name=$(basename "$0")
receipts_dir=${KC_READY_DIR:-$HOME/.claude/kc-ready-for-human-review}

usage() {
  echo "usage: $script_name record|check <branch> [<dir>]" >&2
  exit 2
}

[ "$#" -ge 2 ] || usage
action=$1
branch=$2
dir=${3:-.}
[ -n "$branch" ] || usage
common_dir=$(git -C "$dir" rev-parse --git-common-dir 2>/dev/null) || { echo "$script_name: $dir is not in a git repository" >&2; exit 2; }
repo_id=$(cd "$dir" && cd "$common_dir" && pwd -P)
skip_file=$receipts_dir/skip-branch-$(printf '%s\n%s' "$repo_id" "$branch" | shasum | cut -c1-40)

case "$action" in
  record)
    mkdir -p "$receipts_dir"
    printf 'repo=%s\nbranch=%s\ndate=%s\n' "$repo_id" "$branch" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$skip_file" ;;
  check) [ -f "$skip_file" ] ;;
  *) usage ;;
esac

#!/usr/bin/env bash
# The edit lock of a review round: while topic reviewers grade a saved diff, an edit to the repo under review
# changes what they grade, so guard-review-walk.sh denies every edit inside that repo while a lock exists.
#
#   review-lock.sh start <round-dir> <repo-root>
#       Run before dispatching the topic reviewers: writes <round-dir>/review.lock naming the repo. The round
#       dir is a round folder of a pass (${TMPDIR:-/tmp}/kc-pass-<tree>/round-<k>) or a review folder
#       (${TMPDIR:-/tmp}/kc-review-<id>), where the guard looks for it. The lock also records the repo's content
#       (tree-hash.sh): when the round closes, verify-topic-blocks.sh fails it if the content changed.
#   review-lock.sh lift <round-dir>
#       Only on the person's words that the round is hung: run it as `KC_REVIEW_LOCK_SKIP=1 review-lock.sh lift
#       <round-dir>`. A round that finishes lifts its own lock: verify-topic-blocks.sh removes it when every
#       block is in and its checks pass.
#   review-lock.sh status <round-dir>
#       Prints the lock and exits 0 when the round is locked; exits 1 otherwise.
set -euo pipefail

readonly LOCK_NAME=review.lock

usage() {
  echo "usage: review-lock.sh start <round-dir> <repo-root> | lift <round-dir> | status <round-dir>" >&2
  exit 2
}

[ "$#" -ge 2 ] || usage
action=$1
round_dir=$2
[ -d "$round_dir" ] || { echo "review-lock: $round_dir is not a folder" >&2; exit 2; }
lock_file=$round_dir/$LOCK_NAME

case "$action" in
  start)
    [ "$#" -eq 3 ] || usage
    repo_root=$(cd "$3" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null) || { echo "review-lock: $3 is not a git checkout" >&2; exit 2; }
    repo_root=$(cd "$repo_root" && pwd -P)
    # The content the round opens on: verify-topic-blocks.sh compares it when the round closes, because a guard
    # reads a command's text and never what a script it starts writes.
    start_tree=$(cd "$repo_root" && bash "$(dirname "$0")/tree-hash.sh" 2>/dev/null) || start_tree=""
    printf 'repo=%s\nstarted=%s\ntree=%s\n' "$repo_root" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$start_tree" > "$lock_file"
    echo "review-lock: $repo_root is locked until verify-topic-blocks.sh passes on $round_dir"
    ;;
  lift)
    [ "$#" -eq 2 ] || usage
    if [ "${KC_REVIEW_LOCK_SKIP:-}" != 1 ]; then
      echo "review-lock: the lock lifts when verify-topic-blocks.sh passes on the round. Only the person's words that the round is hung lift it by hand: KC_REVIEW_LOCK_SKIP=1 review-lock.sh lift $round_dir" >&2
      exit 1
    fi
    rm -f "$lock_file"
    echo "review-lock: lifted $round_dir"
    ;;
  status)
    [ -f "$lock_file" ] && cat "$lock_file"
    ;;
  *) usage ;;
esac

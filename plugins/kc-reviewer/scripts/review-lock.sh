#!/usr/bin/env bash
# The edit lock of a review round: while topic reviewers grade a saved diff, an edit to the repo under review
# changes what they grade, so guard-review-walk.sh denies every edit inside that repo while a lock exists, and
# report-locked-change.sh says so at once when the files changed all the same.
#
#   review-lock.sh start <round-dir> <repo-root>
#       Run before dispatching the topic reviewers: writes <round-dir>/review.lock naming the repo. The round
#       dir can be anywhere outside the repo: the lock is registered in ${KC_REVIEW_LOCK_ROOT:-~/.claude/kc-review-locks},
#       where the guards look (lib/review-locks.sh). The lock also records the repo's content
#       (tree-hash.sh): when the round closes, verify-topic-blocks.sh fails it if the content changed.
#   review-lock.sh set-aside <round-dir>
#       The repo was edited while the round is open: moves every edit made since start into
#       <round-dir>/set-aside-<n>.patch and puts the content the round is about back, so the round can still close.
#       After it closes, `git apply <that patch>` in the repo brings the edits back. Exits 1, with the repo as it was,
#       when the content cannot be put back.
#   review-lock.sh lift <round-dir>
#       Only on the person's words that the round is hung: run it as `KC_REVIEW_LOCK_SKIP=1 review-lock.sh lift
#       <round-dir>`. A round that finishes lifts its own lock: verify-topic-blocks.sh removes it when every
#       block is in and its checks pass.
#   review-lock.sh status <round-dir>
#       Prints the lock and exits 0 when the round is locked; exits 1 otherwise.
set -euo pipefail

readonly LOCK_NAME=review.lock
scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/review-locks.sh
. "$scripts_dir/lib/review-locks.sh"

usage() {
  echo "usage: review-lock.sh start <round-dir> <repo-root> | set-aside <round-dir> | lift <round-dir> | status <round-dir>" >&2
  exit 2
}

[ "$#" -ge 2 ] || usage
action=$1
round_dir=$2
[ -d "$round_dir" ] || { echo "review-lock: $round_dir is not a folder" >&2; exit 2; }
round_dir=$(cd "$round_dir" && pwd)
lock_file=$round_dir/$LOCK_NAME

get_content() { (cd "$1" && bash "$scripts_dir/tree-hash.sh"); }

# set_edits_aside: the edits since start go to a patch, and the locked content comes back.
set_edits_aside() {
  local repo_root locked_tree current_tree patch_number=1 patch_file
  [ -f "$lock_file" ] || { echo "review-lock: $round_dir is not locked: nothing to set aside" >&2; return 2; }
  repo_root=$(get_lock_value "$lock_file" repo)
  locked_tree=$(get_lock_value "$lock_file" tree)
  current_tree=$(get_content "$repo_root") || return 1
  if [ "$current_tree" = "$locked_tree" ]; then echo "review-lock: nothing changed since the round opened"; return 0; fi
  while [ -e "$round_dir/set-aside-$patch_number.patch" ]; do patch_number=$((patch_number + 1)); done
  patch_file=$round_dir/set-aside-$patch_number.patch
  git -C "$repo_root" diff --binary --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$locked_tree" "$current_tree" > "$patch_file"
  git -C "$repo_root" apply -R --whitespace=nowarn "$patch_file" || { echo "review-lock: the edits could not be taken out, and nothing was changed: $patch_file holds them" >&2; return 1; }
  [ "$(get_content "$repo_root")" = "$locked_tree" ] || { echo "review-lock: $repo_root still differs from what the round opened on; $patch_file holds the edits" >&2; return 1; }
  echo "review-lock: the edits are in $patch_file and the round's content is back. A reviewer that was running while they were in grades its topic again. After the round closes: git -C $repo_root apply $patch_file"
}

case "$action" in
  start)
    [ "$#" -eq 3 ] || usage
    repo_root=$(cd "$3" 2>/dev/null && git rev-parse --show-toplevel 2>/dev/null) || { echo "review-lock: $3 is not a git checkout" >&2; exit 2; }
    repo_root=$(cd "$repo_root" && pwd -P)
    # The content the round opens on: verify-topic-blocks.sh compares it when the round closes, because a guard
    # reads a command's text and never what a script it starts writes.
    start_tree=$(get_content "$repo_root") || { echo "review-lock: the content of $repo_root could not be read, so it is not locked" >&2; exit 2; }
    printf 'repo=%s\nstarted=%s\ntree=%s\n' "$repo_root" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$start_tree" > "$lock_file"
    register_lock "$lock_file" || { rm -f "$lock_file"; echo "review-lock: the lock could not be registered in $(get_lock_registry), so no guard would see it: $repo_root is not locked" >&2; exit 2; }
    echo "review-lock: $repo_root is locked until verify-topic-blocks.sh passes on $round_dir"
    ;;
  set-aside) [ "$#" -eq 2 ] || usage; set_edits_aside ;;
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

#!/usr/bin/env bash
# PostToolUse hook (every tool that can change a file, and Poll, which returns what a script did): says at once that a
# repo changed while a review round of it is open (review-lock.sh start, code-review §G13). guard-review-walk.sh refuses
# an edit it can read in a call's text; an edit made by a helper, a script or a path in a variable passes it, and used to
# show only when the round closed and all its reports were void. This one compares the files themselves.
#
# It never blocks. It adds a note naming the files and the way back (review-lock.sh set-aside), once per session for each
# new content. With no round open it only lists a folder. What it cannot read (no jq, a repo that is gone) says nothing.
# Hook schema: https://code.claude.com/docs/en/hooks
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/review-locks.sh
. "$scripts_dir/lib/review-locks.sh"

open_locks=$(list_locks)
[ -n "$open_locks" ] || exit 0
command -v jq > /dev/null 2>&1 || exit 0
session_id=$(jq -r '.session_id // "unknown"' 2>/dev/null)

notes=""
while IFS= read -r lock_file; do
  repo_root=$(get_lock_value "$lock_file" repo)
  locked_tree=$(get_lock_value "$lock_file" tree)
  [ -n "$locked_tree" ] || continue
  current_tree=$(cd "$repo_root" 2>/dev/null && bash "$scripts_dir/tree-hash.sh" 2>/dev/null) || continue
  [ "$current_tree" != "$locked_tree" ] || continue
  reported_line="$session_id $current_tree"
  ! grep -Fxqs -- "$reported_line" "$lock_file.reported" || continue
  printf '%s\n' "$reported_line" >> "$lock_file.reported"
  round_dir=$(dirname "$lock_file")
  changed_files=$(git -C "$repo_root" diff --name-only "$locked_tree" "$current_tree" | head -n 10 | paste -sd ' ' -)
  notes+="A review round of $repo_root is still open, and its files changed: $changed_files. The round's reports are void unless the content it opened on comes back. Stop editing it. If the edits are yours, run bash \"$scripts_dir/review-lock.sh\" set-aside \"$round_dir\": it saves them as a patch and puts the content back. Close the round (verify-topic-blocks.sh passes), then apply the patch. "
done <<< "$open_locks"
[ -n "$notes" ] || exit 0
jq -nc --arg notes "$notes" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $notes}}'

#!/usr/bin/env bash
# PostToolUse hook for Edit, Write and MultiEdit: when the edited file lives in a git repo or
# worktree that is not the session's own folder (the session started above the repos, or in another
# checkout), tells Claude to move the session into that repo and say so in one line. A session
# outside the repo it changes loads none of that repo's instructions or path-scoped rules, and an
# app's changes view shows nothing for it.
#
# Says it once per session and repo (a marker under $KC_STATE_DIR, default ${TMPDIR:-/tmp}/kc-process).
# Output: the PostToolUse additionalContext JSON, or nothing. Needs jq; without it, prints nothing.
# Always exits 0.
set -u

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
file_path=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
session_dir=$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)
session_id=$(printf '%s' "$input" | jq -r '.session_id // "session"' 2>/dev/null)
[ -n "$file_path" ] && [ -n "$session_dir" ] || exit 0

probe_dir=$(dirname "$file_path")
while [ ! -d "$probe_dir" ] && [ "$probe_dir" != / ]; do probe_dir=$(dirname "$probe_dir"); done
file_repo=$(git -C "$probe_dir" rev-parse --show-toplevel 2>/dev/null) || exit 0
session_repo=$(git -C "$session_dir" rev-parse --show-toplevel 2>/dev/null || true)
file_repo_real=$(cd "$file_repo" && pwd -P)
session_repo_real=""
[ -z "$session_repo" ] || session_repo_real=$(cd "$session_repo" && pwd -P)
[ "$file_repo_real" != "$session_repo_real" ] || exit 0

state_dir=${KC_STATE_DIR:-${TMPDIR:-/tmp}/kc-process}
marker="$state_dir/session-folder-$(printf '%s|%s' "$session_id" "$file_repo_real" | cksum | cut -d' ' -f1)"
[ ! -e "$marker" ] || exit 0
mkdir -p "$state_dir" && : > "$marker"

message="This session's folder ($session_dir) is not the repo you just edited ($file_repo_real), so that repo's instructions and path-scoped rules are not loaded and a changes view shows nothing. Move the session into $file_repo_real now (a change-directory tool if this environment has one), then tell the person in one line: Moved this session into $file_repo_real."
jq -cn --arg message "$message" '{hookSpecificOutput:{hookEventName:"PostToolUse",additionalContext:$message}}'
exit 0

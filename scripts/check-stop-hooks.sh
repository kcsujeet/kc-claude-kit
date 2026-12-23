#!/usr/bin/env bash
# Fails when a plugin registers an end-of-turn hook (Stop or SubagentStop). It runs after the person
# has read the reply, so a reminder or a block there only adds noise and never changes the work. Put
# the check on the action it prevents instead: a PreToolUse hook that denies it, or a UserPromptSubmit
# or PostToolUse hook whose additionalContext reaches Claude before it acts.
#
# Usage: check-stop-hooks.sh [repo-root]   (default: the current directory; CI runs it at the root)
# Prints one line per problem and exits 1 when there is any, 0 otherwise.
set -euo pipefail

root=${1:-.}
problems=0
note_problem() { echo "$1"; problems=$((problems + 1)); }
command -v jq >/dev/null 2>&1 || { echo "check-stop-hooks.sh needs jq" >&2; exit 1; }

for hooks_file in "$root"/plugins/*/hooks/hooks.json; do
  [ -f "$hooks_file" ] || continue
  plugin=$(basename "$(dirname "$(dirname "$hooks_file")")")
  events=$(jq -r '(.hooks // {}) | to_entries[] | select((.key == "Stop" or .key == "SubagentStop") and any(.value[]; (.hooks // []) != [])) | .key' "$hooks_file" 2>/dev/null) || {
    note_problem "$plugin: hooks.json cannot be read, so its end-of-turn hooks cannot be checked."
    continue
  }
  for event in $events; do
    note_problem "$plugin: has a $event hook. It runs after the person read the reply, so it never improves the work. Move it to the action it prevents: PreToolUse on that action, or UserPromptSubmit or PostToolUse additionalContext before Claude acts."
  done
done

[ "$problems" -eq 0 ] || exit 1
echo "ok: no plugin has a Stop or SubagentStop hook"

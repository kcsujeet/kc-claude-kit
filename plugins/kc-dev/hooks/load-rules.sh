#!/usr/bin/env bash
# Gives Claude the rules pages (rules/*.md) for the file it just opened or changed, each page once per
# session and per agent. After a compaction or a clear the pages are given again, since their text is gone.
# scripts/pages-for.sh says which pages a file gets.
# The pages of one call stay under MAX_CHARS, because Claude Code cuts a hook's text at 10,000 characters; the
# gap leaves room for the opening sentence. A page that does not fit is given on the next matching file.
#
# Reads the hook's JSON on stdin. Prints nothing when no page is due. Always exits 0: a rules page is help,
# never a reason to stop the work. Needs jq.
set -u

readonly MAX_CHARS=9500
plugin_dir=$(cd "$(dirname "$0")/.." && pwd) || exit 0

IFS=$'\x1f' read -r event session_id agent_id file_path < <(
  jq -r '[.hook_event_name, .session_id, .agent_id // "main", .tool_input.file_path // ""] | join("\u001f")' 2>/dev/null
) || exit 0
[[ "$session_id" =~ ^[A-Za-z0-9_-]+$ && "$agent_id" =~ ^[A-Za-z0-9_-]+$ ]] || exit 0

given_dir="${KC_DEV_STATE_DIR:-${TMPDIR:-/tmp}/kc-dev-rules-$(id -u)}/$session_id/$agent_id"
if [ "$event" = SessionStart ]; then
  rm -rf "$given_dir"
  exit 0
fi

[ -f "$file_path" ] || exit 0

rules_text=""
while IFS= read -r page; do
  marker="$given_dir/$(basename "$page" .md)"
  [ ! -e "$marker" ] || continue
  page_text=$(awk 'front < 2 { if ($0 == "---") front++; next } { print }' "$page")
  [ $((${#rules_text} + ${#page_text})) -le "$MAX_CHARS" ] || continue
  # Two files opened at once run this hook twice: the one that creates the marker gives the page.
  mkdir -p "$given_dir" 2>/dev/null || exit 0
  (set -o noclobber && : > "$marker") 2>/dev/null || continue
  rules_text+="$page_text"$'\n'
done < <(bash "$plugin_dir/scripts/pages-for.sh" "$file_path")

[ -n "$rules_text" ] || exit 0
jq -n --arg event "$event" --arg text "Rules for the code in this file. The repo's own rules win where they differ."$'\n'"$rules_text" \
  '{hookSpecificOutput: {hookEventName: $event, additionalContext: $text}}'
exit 0

#!/usr/bin/env bash
# Gives Claude the rules pages (rules/*.md) for the file it just opened or changed, each page once per
# session and per agent. After a compaction or a clear the pages are given again, since their text is gone.
#
# A page's frontmatter says which files it is for:
#   paths:     glob patterns, one per line, matched against the path inside the repo (`*` also crosses
#              folders, and a pattern may hold {a,b} groups)
#   contains:  optional extended regex; a file matched by paths gets the page only when its text matches
#   also:      optional patterns like those of paths, whose files get the page whatever they contain
# The text printed by one call stays under MAX_CHARS, because Claude Code cuts a hook's text at 10,000
# characters. A page that does not fit is given on the next matching file.
#
# Reads the hook's JSON on stdin. Prints nothing when no page is due. Always exits 0: a rules page is help,
# never a reason to stop the work. Needs jq.
set -u

readonly MAX_CHARS=9500
rules_dir=$(cd "$(dirname "$0")/../rules" && pwd) || exit 0
command -v jq >/dev/null 2>&1 || exit 0

IFS=$'\x1f' read -r event session_id agent_id file_path < <(
  jq -r '[.hook_event_name, .session_id, .agent_id // "main", .tool_input.file_path // ""] | join("\u001f")' 2>/dev/null
) || exit 0
[[ "$session_id" =~ ^[A-Za-z0-9_-]+$ && "$agent_id" =~ ^[A-Za-z0-9_-]+$ ]] || exit 0

given_dir="${KC_DEV_STATE_DIR:-${TMPDIR:-/tmp}/kc-dev-rules}/$session_id/$agent_id"
if [ "$event" = SessionStart ]; then
  rm -rf "$given_dir"
  exit 0
fi

[ -f "$file_path" ] || exit 0
case "$file_path" in
  */node_modules/* | */vendor/* | */dist/* | */.git/* | *.min.js) exit 0 ;;
esac

# The path inside the repo, so a folder above it (~/api/shop) never picks a page.
repo_dir=$(git -C "$(dirname "$file_path")" rev-parse --show-toplevel 2>/dev/null) || repo_dir=""
real_path="$(cd "$(dirname "$file_path")" 2>/dev/null && pwd -P)/$(basename "$file_path")"
repo_path=$real_path
[ -z "$repo_dir" ] || repo_path=${real_path#"$repo_dir"}

# One line per page and pattern: <page> US <pattern> US <contains regex or nothing>.
list_page_patterns() {
  awk '
    FNR == 1 { flush(); page = FILENAME; contains = ""; count = 0; in_front = 1; list = ""; next }
    !in_front { next }
    $0 == "---" { in_front = 0; next }
    /^contains: / { contains = substr($0, 11); next }
    /^(paths|also):$/ { list = $0; next }
    /^  - "/ { line = $0; sub(/^  - "/, "", line); sub(/"$/, "", line); add_patterns(line) }
    function add_patterns(glob,   open_at, close_at, options, total, i) {
      gsub(/\/\*\*\//, "/*", glob) # "a/**/b" also matches "a/b"
      open_at = index(glob, "{"); close_at = index(glob, "}")
      if (!open_at) { patterns[++count] = glob; needs_text[count] = (list == "paths:"); return }
      total = split(substr(glob, open_at + 1, close_at - open_at - 1), options, ",")
      for (i = 1; i <= total; i++)
        add_patterns(substr(glob, 1, open_at - 1) options[i] substr(glob, close_at + 1))
    }
    function flush(   i) { for (i = 1; i <= count; i++) printf "%s\037%s\037%s\n", page, patterns[i], (needs_text[i] ? contains : "") }
    END { flush() }
  ' "$rules_dir"/*.md
}

rules_text=""
chosen_page=""
while IFS=$'\x1f' read -r page pattern contains; do
  [ "$page" != "$chosen_page" ] || continue
  # shellcheck disable=SC2053 # the pattern is a glob on purpose
  [[ "$repo_path" == $pattern ]] || continue
  marker="$given_dir/$(basename "$page" .md)"
  [ ! -e "$marker" ] || continue
  [ -z "$contains" ] || grep -qE -- "$contains" "$file_path" 2>/dev/null || continue
  chosen_page=$page
  page_text=$(awk 'front < 2 { if ($0 == "---") front++; next } { print }' "$page")
  [ $((${#rules_text} + ${#page_text})) -le "$MAX_CHARS" ] || continue
  # Two files opened at once run this hook twice: the one that creates the marker gives the page.
  mkdir -p "$given_dir" 2>/dev/null || exit 0
  (set -o noclobber && : > "$marker") 2>/dev/null || continue
  rules_text+="$page_text"$'\n'
done < <(list_page_patterns)

[ -n "$rules_text" ] || exit 0
jq -n --arg event "$event" --arg text "Rules for the code in this file. The repo's own rules win where they differ."$'\n'"$rules_text" \
  '{hookSpecificOutput: {hookEventName: $event, additionalContext: $text}}'
exit 0

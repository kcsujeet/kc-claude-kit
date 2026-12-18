#!/usr/bin/env bash
# PreToolUse hook (Bash, REPL, Write, Edit, MultiEdit): denies launching a visible browser for a walk when the
# session already has the agent's built-in browser tools (kc-qa:test-the-change, ui checklist §UI25). A walk runs in the built-in pane,
# fronted, so the person watching sees it; a second visible browser needs its own sign-in and is not the
# one they are watching. Headless is for measurements and video frames only.
#
# Denied, when the session's transcript names the built-in browser tools (mcp__Claude_Browser__*):
#   - a Bash command (or the shell commands of REPL code, the text inside $`...`) that has `--headed` outside
#     quotes, or a Chrome or Chromium start (`open -a "Google Chrome"`, `google-chrome`, `chromium`) with no
#     `--headless`;
#   - any of those tools whose text sets headless to false outside a quoted string, or in a launch call
#     inside quotes, as in `node -e "launch({ headless: false })"`.
# Quoted text is a message or a string, not a launch: a commit message, an echo, or a script that only checks for
# the flag (`args.includes('--headed')`) passes.
# The message points to the built-in pane and to its saved screenshots (image files in the session's
# tool-results folder), so a second browser is not needed to get files.
# A command that starts with `KC_HEADED_BROWSER_OK=1` is let through: only on the person's own words.
# A file under tests, specs, fixtures or evals, and a .md or .txt file, is text about a launch and is let through.
# Without jq, a transcript or a match, it allows. Prints the deny JSON or nothing. Always exits 0.
# Hook schema: https://code.claude.com/docs/en/hooks
set -u

readonly BUILT_IN_TOOLS='mcp__Claude_Browser__'
readonly HEADLESS_OFF='headless[[:space:]"'"'"']*[:=][[:space:]]*(false|False|0)'
readonly HEADED_FLAG='(^|[[:space:]])--headed([[:space:]`]|$)'
readonly LAUNCH_HEADLESS_OFF='launch[A-Za-z]*[[:space:]]*\([^)]*headless[[:space:]"'"'"']*[:=][[:space:]]*(false|False|0)'
readonly VISIBLE_BROWSER_START='(open[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*"?(Google Chrome|Chromium)|(^|[[:space:];&|(])(google-chrome|google-chrome-stable|chromium|chromium-browser)([[:space:]]|$))'

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
[ "$(printf '%s' "$payload" | jq -r '.hook_event_name // empty' 2>/dev/null)" = PreToolUse ] || exit 0
tool_name=$(printf '%s' "$payload" | jq -r '.tool_name // empty' 2>/dev/null)

# shellcheck disable=SC2016  # the REPL pattern is a literal dollar-backtick
case "$tool_name" in
  Bash) text=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null) ;;
  REPL) text=$(printf '%s' "$payload" | jq -r '.tool_input.code // empty' 2>/dev/null | { grep -oE '\$`[^`]*`' || true; }) ;;
  Write) text=$(printf '%s' "$payload" | jq -r '.tool_input.content // empty' 2>/dev/null) ;;
  Edit) text=$(printf '%s' "$payload" | jq -r '.tool_input.new_string // empty' 2>/dev/null) ;;
  MultiEdit) text=$(printf '%s' "$payload" | jq -r '[.tool_input.edits[]?.new_string] | join("\n")' 2>/dev/null) ;;
  *) exit 0 ;;
esac
[ -n "$text" ] || exit 0
# Text about a launch (a test, a fixture, a doc) is not a launch.
if [ "$tool_name" != Bash ] && [ "$tool_name" != REPL ]; then
  file_path=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
  if grep -Eq '(^|/)(tests?|specs?|fixtures|evals)/|\.(md|txt)$' <<< "$file_path"; then exit 0; fi
fi

# Quoted text (a message, a string) is not a launch; only what stays outside quotes is judged, except a launch call
# whose headless option is off, which counts quoted too (node -e "...").
unquoted=$(printf '%s' "$text" | sed -E "s/'[^']*'//g; s/\"[^\"]*\"//g")
is_launch=false
if grep -Eq "$LAUNCH_HEADLESS_OFF" <<< "$text"; then is_launch=true; fi
if grep -Eq "$HEADLESS_OFF" <<< "$unquoted"; then is_launch=true; fi
if [ "$tool_name" = Bash ] || [ "$tool_name" = REPL ]; then
  if grep -Eq "$HEADED_FLAG" <<< "$unquoted"; then is_launch=true; fi
  if grep -Eq "$VISIBLE_BROWSER_START" <<< "$text" && ! grep -Eq -- '--headless' <<< "$text"; then is_launch=true; fi
fi
[ "$is_launch" = true ] || exit 0
if grep -Eq '^[[:space:]]*(\$`)?KC_HEADED_BROWSER_OK=1([[:space:]]|$)' <<< "$text"; then exit 0; fi

# The built-in tools are in the session only when its transcript names them.
transcript_path=$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)
[ -n "$transcript_path" ] && [ -r "$transcript_path" ] || exit 0
grep -qF "$BUILT_IN_TOOLS" "$transcript_path" || exit 0

reason="Blocked by the kc-qa plugin: this opens a visible browser, but this session has the built-in browser pane. Walk there (fronted, so the person sees it): navigate, click and take screenshots with the built-in browser tools. Each screenshot is saved as an image file under the session's tool-results folder (beside the transcript at $transcript_path), so list that folder for the captures instead of opening a second browser. Headless is only for measurements and video frames: use headless there. Record the browser on the walk receipt (browser<TAB>built-in pane). Only the person's own words let a visible browser through: start the command with KC_HEADED_BROWSER_OK=1."
jq -n --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
exit 0

#!/usr/bin/env bash
# PreToolUse guard for sharing an investigation's findings (kc-engineer:investigate). When the checkout's
# current branch has an investigation write-up at `$(git rev-parse --git-path kc-investigation)/<branch>.md`,
# a command that opens a pull request or writes a comment or review from that checkout
# (`gh pr create`, `gh pr comment`, `gh pr review`, `gh issue comment`, a `gh api` call to a
# comments endpoint with a write method or fields, or an MCP tool whose name pairs create, add,
# post, save, update or reply with comment, as in save_comment or comment_create) is denied while
# `check-investigation.sh` fails on the write-up, with its problems in the reason. Reading
# comments (a `gh api` GET, an MCP list or get tool) is never denied: those are records the
# investigation reads. No write-up, another command, or a passing write-up: nothing printed. The
# checkout is the payload's cwd, or the directory of a leading `cd <dir> &&`. Without jq it reads
# nothing and lets every call through (it never blocks what it can't read). Output: the deny JSON
# or nothing; always exits 0.
set -u

hook_dir=$(cd "$(dirname "$0")" && pwd)
checker="$hook_dir/../skills/investigate/scripts/check-investigation.sh"
# shellcheck source=../scripts/lib/kit-path.sh
. "$hook_dir/../scripts/lib/kit-path.sh"

# Prints the value of a payload field, read with jq.
get_field() {
  printf '%s' "$1" | jq -r "$2 // empty" 2>/dev/null
}

# True when the command opens a pull request or writes a comment or review. A `gh api` call to a
# comments endpoint counts only with a write method or fields; a plain GET reads.
is_sharing_command() {
  local is_comments_api=false is_write_call=false
  printf '%s' "$1" | grep -Eq '(^|[;&|[:space:](])gh[[:space:]]+(pr[[:space:]]+(create|comment|review)|issue[[:space:]]+comment)([[:space:]]|$)' && return 0
  printf '%s' "$1" | grep -Eq '(^|[;&|[:space:](])gh[[:space:]]+api[[:space:]].*comments' && is_comments_api=true
  printf '%s' "$1" | grep -Eq '(-X|--method)[[:space:]=]*(POST|PATCH|PUT)|(^|[[:space:]])(-f|-F|--field|--raw-field|--input)([[:space:]=]|$)' && is_write_call=true
  [ "$is_comments_api" = true ] && [ "$is_write_call" = true ]
}

# True when an MCP tool writes a comment: its name (the part after the last __) starts with create,
# add, post, save, update or reply and says comment somewhere after it (save_comment,
# add_comment_to_issue, addCommentToIssue), or starts with comment and a verb (comment_create).
# The server part is not read, so a server named like a verb (postgres) changes nothing.
is_comment_writing_tool() {
  local tool_part=${1##*__}
  printf '%s' "$tool_part" | grep -Eiq '^(create|add|post|save|update|reply)[_-]?([a-z0-9]*[_-]?)*comment|^comments?[_-]?(create|add|post|save|update|reply)'
}

escape_json() {
  local text=$1
  text=${text//\\/\\\\}
  text=${text//\"/\\\"}
  text=${text//$'\t'/ }
  printf '%s' "$text" | awk 'BEGIN { ORS = "" } { if (NR > 1) print "\\n"; print }'
}

handle_investigation_hook() {
  local hook_input tool_name command dir branch write_up problems
  hook_input=$(cat)
  command -v jq >/dev/null 2>&1 || exit 0
  tool_name=$(get_field "$hook_input" '.tool_name')
  dir=$(get_field "$hook_input" '.cwd')
  case "$tool_name" in
    Bash)
      command=$(get_field "$hook_input" '.tool_input.command')
      is_sharing_command "$command" || exit 0
      # Only Bash needs the shell reader: without it Bash goes unread and the comment tools stay held.
      # shellcheck source=/dev/null
      . "$(kit_plugin_root kc-handbook)/scripts/lib/shell-write-targets.sh" 2>/dev/null || exit 0
      dir=$(get_shell_command_dir "$command" "$dir")
      ;;
    mcp__*) is_comment_writing_tool "$tool_name" || exit 0 ;;
    *) exit 0 ;;
  esac
  [ -n "$dir" ] || dir=$PWD
  branch=$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null) || exit 0
  write_up=$(cd "$dir" && git rev-parse --path-format=absolute --git-path "kc-investigation/$branch.md" 2>/dev/null) || exit 0
  [ -f "$write_up" ] || exit 0
  problems=$(bash "$checker" "$write_up" 2>&1) && exit 0
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked by the kc-engineer plugin: the investigation write-up for this branch (%s) does not pass check-investigation.sh, so its findings are not ready to share. Fill each box with evidence from the records that already exist (kc-engineer:investigate), then try again. Problems:\\n%s"}}\n' \
    "$(escape_json "$write_up")" "$(escape_json "$problems")"
  exit 0
}

handle_investigation_hook

# shellcheck shell=bash
# Reads a Bash hook's payload and splits its command, for the kit's hooks. Sourced, never executed.
# Lives in kc-reviewer because its guard on GitHub posts needs it; kc-process's hook-input.sh builds on it.
#
# KC_GUARD_NO_JQ=1 forces the sed fallback (used by the tests).

# Where a `gh` command starts in a segment: `gh` as a whole word, then its subcommand.
# shellcheck disable=SC2034 # read by the scripts that source this file
readonly GH_COMMAND_START='(^|[^[:alnum:]_.-])gh[[:space:]]+'

# Prints a top-level or tool_input string field of the payload: `command`
# comes from tool_input, `stdout` from tool_response (a string response counts as its stdout),
# `cwd` and `prompt` from the top level.
extract_field() {
  local input="$1" field="$2" path
  case "$field" in
    command) path='.tool_input.command' ;;
    stdout) path='(.tool_response.stdout? // (.tool_response | strings))' ;;
    *) path=".$field" ;;
  esac
  if [ "${KC_GUARD_NO_JQ:-0}" != 1 ] && command -v jq >/dev/null 2>&1; then
    printf '%s' "$input" | jq -r "$path // empty" 2>/dev/null
    return
  fi
  # JSON strings hold no raw newlines, so joining lines is safe. The capture
  # keeps escapes such as \" and \n; the callers tolerate them.
  printf '%s' "$input" \
    | tr '\n' ' ' \
    | sed -nE 's/.*"'"$field"'"[[:space:]]*:[[:space:]]*"(([^"\\]|\\.)*)".*/\1/p' \
    | sed -e 's/\\n/\
/g' -e 's/\\"/"/g'
}

# One shell segment per line: split on newlines, ;, &&, || and |.
split_segments() {
  printf '%s\n' "$1" | sed -e 's/&&/\
/g' -e 's/||/\
/g' -e 's/;/\
/g' -e 's/|/\
/g'
}

# Prints the PreToolUse deny JSON for <reason>, any text (jq encodes it; without jq the quotes and backslashes are dropped).
print_deny_reason() {
  if command -v jq > /dev/null 2>&1; then
    printf '%s' "$1" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
  else
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}' "$(printf '%s' "$1" | sed 's/["\\]//g')"
  fi
}

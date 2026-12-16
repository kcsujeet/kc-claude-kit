#!/usr/bin/env bash
# PreToolUse guard for Bash and the REPL tool: while a call waits, the person hears nothing and has to ask for an
# update; a wait on several results returns only when the slowest ends; and a long timeout hides a hang. It denies a
# command or REPL script that
#
#   a. starts two or more CI watches (CI_WATCH below), chained or inside Promise.all; or
#   b. can wait over 10 minutes on anything (a build, a test suite, a worker, a CI run): the call's timeout parameter or
#      a .timeout(n) above 600000 ms, a sleep or `timeout <n>` over 600 seconds, or a sleep(n) over 600000 ms.
#
# Poll each result on its own with a short timeout, act on each as it lands, and say in a line where the work stands
# each time a wait returns. A long command runs in the background instead (run_in_background), which is never denied.
# A call is judged on what it runs: a watch that is only named, in text it prints, searches for or writes to a file, is
# not a watch. It never blocks what it can't read: no jq or an unreadable payload exits 0.
#
# Output: the PreToolUse deny JSON, or nothing. Hook schema: https://code.claude.com/docs/en/hooks
set -u

scripts_dir=$(dirname "$0")
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

readonly CI_WATCH='gh[[:space:]]+(pr[[:space:]]+checks[^;&|"'"'"'`]*--watch|run[[:space:]]+watch)'
# In a REPL script a command runs only where one is started: a $ template or call, or a tool's command field.
# shellcheck disable=SC2016 # the script's own $ and backticks, not the shell's
readonly REPL_COMMANDS='[$]`[^`]*`|([$][(]|command:)[[:space:]]*("[^"]*"|'"'[^']*'"'|`[^`]*`)'
readonly VARIABLE_COMMAND='[$][(][[:space:]]*[A-Za-z_]'
# sleep or timeout as the command that runs, with its number: an option of another command (--timeout 60000) is not one.
readonly TIMED_COMMAND='(^|[;&|("'"'"'`])[[:space:]]*((do|then|else|sudo|env|command|time|nohup|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*)[[:space:]]+)*(/[^[:space:]]*/)?(sleep|timeout)([[:space:]]+(-[ks][[:space:]]+[^[:space:]]+|-[^[:space:]]+))*[[:space:]]+[0-9]+[smh]?'
readonly MAX_WAIT_SECONDS=600
readonly MAX_WAIT_MS=$((MAX_WAIT_SECONDS * 1000))

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
tool=$(printf '%s' "$payload" | jq -r '.tool_name // empty' 2>/dev/null) || exit 0
script=$(printf '%s' "$payload" | jq -r '.tool_input.command // .tool_input.code // empty' 2>/dev/null) || exit 0
[ -n "$script" ] || exit 0
[ "$(printf '%s' "$payload" | jq -r '.tool_input.run_in_background // false' 2>/dev/null)" != true ] || exit 0

# The commands the call runs, with text it only names left out.
run_commands=""
# shellcheck disable=SC2329 # walk_segments calls it by name
add_run_command() { run_commands="$run_commands$1"$'\n'; }
if [ "$tool" = REPL ]; then
  # A command started from a variable ($(watch)) is written elsewhere in the script, so the whole script is read.
  if [[ $script =~ $VARIABLE_COMMAND ]]; then run_commands=$script
  else run_commands=$(printf '%s' "$script" | tr '\n' ' ' | grep -Eo "$REPL_COMMANDS" || true); fi
else
  walk_segments "$script" . add_run_command
fi

watch_count=$(printf '%s\n' "$run_commands" | grep -Eo "$CI_WATCH" | wc -l | tr -d ' ')
if [ "$watch_count" -ge 2 ]; then
  print_pretooluse_deny "Blocked by the kc-process plugin: this call waits on $watch_count CI watches together, so it returns only when the slowest ends: the first result sits unused and a hung one hides. Poll each result on its own with a short timeout and act on each as it lands."
  exit 0
fi

# get_largest_number: the largest of the numbers on stdin, 0 when none.
get_largest_number() { awk '{ gsub(/_/, ""); if ($0 ~ /^[0-9]+$/ && $0 + 0 > largest) largest = $0 + 0 } END { print largest + 0 }'; }
longest_ms=$({
  printf '%s' "$payload" | jq -r '.tool_input.timeout // empty | tostring' 2>/dev/null
  [ "$tool" != REPL ] || printf '%s\n' "$script" | grep -Eo '(\.timeout|(^|[^[:alnum:]_.])sleep)\([0-9_]+\)' | tr -dc '0-9\n_'
} | get_largest_number)
longest_seconds=$(printf '%s\n' "$run_commands" | grep -Eo "$TIMED_COMMAND" \
  | awk '{ seconds = $NF + 0; if ($NF ~ /m$/) seconds *= 60; if ($NF ~ /h$/) seconds *= 3600; print seconds }' | get_largest_number)
if [ "$longest_ms" -gt "$MAX_WAIT_MS" ] || [ "$longest_seconds" -gt "$MAX_WAIT_SECONDS" ]; then
  print_pretooluse_deny "Blocked by the kc-process plugin: this call can wait over 10 minutes, which hides a hang and leaves the person with no news. Run the long command in the background, or wait on it with a short timeout (10 minutes at most); each time a wait returns, tell the person in a line what is done, what is running and how long it has taken, without being asked."
fi
exit 0

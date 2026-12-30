#!/usr/bin/env bash
# Tells Claude to watch a pull request, with the command to run. Without this, a session that ends its turn there
# never hears about a review or an answer unless the person says so. Three moments:
#   merged   a merge the person said yes to: the change still has to be checked in production
#   opened   the person's own was opened: watch it for reviews and turn on the app's Auto-fix
#   posted   a review or comment went to someone else's, known by the KC_POST_APPROVED=1 that
#            hooks/guard-commands.sh asks for: watch it for the author's pushes and replies
# lib/read-commands.pl reads the command, as for the blocks, so one that only mentions these is left alone. Reads the
# hook's JSON on stdin, which arrives only for a command that succeeded. Prints nothing for any other command, or when
# no pull request was opened. Always exits 0: a reminder is help, never a reason to stop the work. Needs jq and perl.
# shellcheck disable=SC2016 # the awk conditions are text here
set -u

payload=$(cat)
command_text=$(jq -r '.tool_input.command // empty' <<< "$payload" 2> /dev/null) || exit 0
grep -qE 'gh[[:space:]]' <<< "$command_text" || exit 0
output=$(jq -r '.tool_response | .. | strings' <<< "$payload" 2> /dev/null)
folder=$(jq -r '.cwd // empty' <<< "$payload" 2> /dev/null)
hooks_dir=$(cd "$(dirname "$0")" && pwd)
watch=$(dirname "$hooks_dir")/skills/finish/scripts/watch-pr.sh
actions=$(perl "$hooks_dir/lib/read-commands.pl" "${folder:-$PWD}" <<< "$command_text" 2> /dev/null | tr '\037' '\t') || exit 0

say() {
  jq -n --arg text "$1" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $text}}'
  exit 0
}

# remind <why> <option of watch-pr.sh, or empty> <what to read> <what to do with it> <address>...
remind() {
  local why=$1 option=$2 read_what=$3 then_do=$4 address runs=""
  shift 4
  for address in "$@"; do runs="$runs
bash \"$watch\" \"$address\"${option:+ $option}"; done
  say "$why Run this in the background, unless a listener for it is already running:$runs
It ends at the first event. Then start it again first, and read the pull request's $read_what after that. $then_do"
}

# count_actions <awk condition>: how many of the command's actions meet it.
count_actions() { awk -F '\t' "$1 { count++ } END { print count + 0 }" <<< "$actions"; }

if [ "$(count_actions '$1 == "post" && $2 == 1')" -gt 0 ]; then
  # The address the command names, else the one GitHub answered with. A comment's own text may link to another pull
  # request, so of an answer in JSON only its html_url counts.
  address=$(sed -nE 's#.*repos/([[:alnum:]_.-]+/[[:alnum:]_.-]+)/(pulls|issues)/([0-9]+).*#https://github.com/\1/pull/\3#p' <<< "$command_text" | tail -1)
  if [ -z "$address" ]; then
    answer=$(jq -r '.tool_response | if type == "object" then .stdout // empty else strings end' <<< "$payload" 2> /dev/null)
    link=$(jq -r 'if type == "array" then .[0] else . end | .html_url // empty' <<< "$answer" 2> /dev/null) || link=$answer
    address=$(grep -oE 'https://github\.com/[^/[:space:]"]+/[^/[:space:]"]+/pull/[0-9]+' <<< "$link" | tail -1)
  fi
  remind "Watch this pull request for the author's answer until it is merged or closed, without being asked, and tell the person that you do." \
    --commits "new commits, replies and state" "The kc-dev:comment-on-pr skill says what to do with them." "${address:-<pull request url>}"
fi

[ "$(count_actions '$1 == "merge" && $2 == 1')" -eq 0 ] ||
  say "Merged: now check the change in production, as the kc-dev:finish skill says under Watching."

opened=$(count_actions '$1 == "open" || $1 == "stack"')
[ "$opened" -gt 0 ] || exit 0
# gh prints a new pull request's address alone on a line; the API answers with JSON.
addresses=$(sed -nE 's#^[[:space:]]*(https://github\.com/[^/[:space:]]+/[^/[:space:]]+/pull/[0-9]+)[[:space:]]*$#\1#p' <<< "$output")
# gh stack prints "Created PR #12 (<address>) for <branch>" instead.
[ "$(count_actions '$1 == "stack"')" -eq 0 ] || addresses=$(printf '%s\n%s' "$addresses" "$(sed -nE 's#.*Created PR [^h]*(https://github\.com/[^/[:space:]]+/[^/[:space:]]+/pull/[0-9]+).*#\1#p' <<< "$output")" | sed '/^$/d' | awk '!seen[$0]++')
[ -n "$addresses" ] || addresses=$(jq -r '.tool_response.stdout // empty | fromjson? | .html_url // empty' <<< "$payload" 2> /dev/null)
[ -n "$addresses" ] || exit 0
# The last ones, in case the command printed others before. A stack or a loop opens more than the command names.
if [ "$(count_actions '$1 == "stack"')" -eq 0 ] && ! grep -qE '(^|[;&|[:space:]])for[[:space:]]' <<< "$command_text"; then
  addresses=$(tail -n "$opened" <<< "$addresses")
fi
# shellcheck disable=SC2086  # one address a word
remind "Watch each pull request this opened until it is merged or closed, without being asked." "" "reviews, comments and state" \
  "Also turn on the app's Auto-fix for each, without asking, when you have the tools: mcp__ccd_pr__bind_pr, then mcp__ccd_pr__set_monitor with auto_fix and address_comments true. Tell the person it is on; auto-merge stays off. The kc-dev:finish skill says the rest, under Watching. Leave the watcher out when you merge it yourself right away." $addresses

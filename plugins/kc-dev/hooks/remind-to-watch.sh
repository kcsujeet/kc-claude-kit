#!/usr/bin/env bash
# After a review or a comment was posted on someone else's pull request, tells Claude to watch it for the author's
# answer, with the command to run. Without this, nobody looks until the person asks.
# Reads the hook's JSON on stdin. Prints nothing for any other command. A post on someone else's pull request is
# known by the KC_POST_APPROVED=1 that hooks/guard-commands.sh asks for. Always exits 0: a reminder is help, never a
# reason to stop the work. Needs jq.
set -u

payload=$(cat)
command_text=$(jq -r '.tool_input.command // empty' <<< "$payload" 2> /dev/null) || exit 0
grep -qE '(^|[^[:alnum:]_])KC_POST_APPROVED=1[[:space:]]' <<< "$command_text" || exit 0

# The address GitHub answered with, else the one the command names.
address=$(jq -r '.tool_response | .. | strings' <<< "$payload" 2> /dev/null |
  grep -oE 'https://github\.com/[^/[:space:]"]+/[^/[:space:]"]+/pull/[0-9]+' | tail -1)
[ -n "$address" ] ||
  address=$(sed -nE 's#.*repos/([^/[:space:]]+/[^/[:space:]]+)/pulls/([0-9]+).*#https://github.com/\1/pull/\2#p' <<< "$command_text" | tail -1)

events=com.github.pull_request.head.changed.v1,com.github.pull_request.review.submitted.v1,com.github.pull_request.state.changed.v1
jq -n --arg text "Watch this pull request for the author's answer until it is merged or closed, without being asked, and tell the person that you do. Unless a listener for it is already running, run this in the background:
gh event listen --resource ${address:-<pull request url>} --event $events
It ends at the first event. Then start it again first, and read the new commits, replies and state after that. The kc-dev:comment-on-pr skill says what to do with them." \
  '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $text}}'
exit 0

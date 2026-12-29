#!/usr/bin/env bash
# After a review or a comment was posted on someone else's pull request, tells Claude to watch it for the author's
# answer, with the command to run. Without this, nobody looks until the person asks.
# Reads the hook's JSON on stdin. Prints nothing for any other command. A post on someone else's pull request is
# known by the KC_POST_APPROVED=1 that hooks/guard-commands.sh asks for. Always exits 0: a reminder is help, never a
# reason to stop the work. Needs jq.
set -u

payload=$(cat)
command_text=$(jq -r '.tool_input.command // empty' <<< "$payload" 2> /dev/null) || exit 0
post='(^|[;&|(])[[:space:]]*KC_POST_APPROVED=["'"'"']?1["'"'"']?[[:space:]]+([A-Za-z_]+=[^[:space:]]*[[:space:]]+)*gh[[:space:]]'
grep -qE "$post" <<< "$command_text" || exit 0

# The address the command names, else the one GitHub answered with. A comment's own text may link to another pull
# request, so of an answer in JSON only its html_url counts.
address=$(sed -nE 's#.*repos/([[:alnum:]_.-]+/[[:alnum:]_.-]+)/(pulls|issues)/([0-9]+).*#https://github.com/\1/pull/\3#p' <<< "$command_text" | tail -1)
if [ -z "$address" ]; then
  output=$(jq -r '.tool_response | if type == "object" then .stdout // empty else strings end' <<< "$payload" 2> /dev/null)
  link=$(jq -r 'if type == "array" then .[0] else . end | .html_url // empty' <<< "$output" 2> /dev/null) || link=$output
  address=$(grep -oE 'https://github\.com/[^/[:space:]"]+/[^/[:space:]"]+/pull/[0-9]+' <<< "$link" | tail -1)
fi

events=com.github.pull_request.head.changed.v1,com.github.pull_request.review.submitted.v1,com.github.pull_request.state.changed.v1
jq -n --arg text "Watch this pull request for the author's answer until it is merged or closed, without being asked, and tell the person that you do. Unless a listener for it is already running, run this in the background:
gh event listen --resource ${address:-<pull request url>} --event $events
It ends at the first event. Then start it again first, and read the new commits, replies and state after that. The kc-dev:comment-on-pr skill says what to do with them." \
  '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $text}}'
exit 0

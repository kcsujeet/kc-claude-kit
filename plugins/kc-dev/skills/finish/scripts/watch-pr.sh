#!/usr/bin/env bash
# Waits until something happens on a pull request, says what, and ends. Run it in the background.
#   watch-pr.sh <pull request url> [--commits]     --commits also ends on new commits, for someone else's pull request
# `gh event listen` alone loses what happens while its connection is down, and it does not end on reconnecting. So each
# time it connects, this reads the pull request again and compares it with how it looked at the start.
# When the pull request was merged, it says that the next step is the check in production.
# Exit codes: 0 something happened, 2 not watching (wrong use, or the listener stopped). Needs gh with `gh event`.
set -u

usage() { echo "usage: watch-pr.sh <pull request url> [--commits]" >&2; exit 2; }
address=${1:-}
case $address in https://*/pull/*) ;; *) usage ;; esac
events=com.github.pull_request.review.submitted.v1,com.github.pull_request.state.changed.v1,com.github.pull_request.merge_conflict.v1
commits=
case ${2:-} in
  "") ;;
  --commits) commits=,headRefOid events=$events,com.github.pull_request.head.changed.v1 ;;
  *) usage ;;
esac

look() {
  gh pr view "$address" --json "state,reviews,comments$commits" \
    --jq '[.state, .headRefOid, (.reviews | map(.author.login + " " + .state)), (.comments | length)] | tostring' 2> /dev/null
}

# report <what happened>: says it, adds what a merge still needs, and ends.
report() {
  echo "$1"
  [ "$(gh pr view "$address" --json state --jq .state 2> /dev/null)" != MERGED ] ||
    echo "merged: now check the change in production, as the kc-dev:finish skill says under Watching"
  exit 0
}

work_dir=$(mktemp -d)
listener=
trap '[ -z "$listener" ] || kill "$listener" 2> /dev/null; rm -rf "$work_dir"' EXIT
trap 'exit 2' INT TERM

start=$(look)
[ -n "$start" ] || { echo "not watching: could not read $address" >&2; exit 2; }
mkfifo "$work_dir/stream"
gh event listen --resource "$address" --event "$events" > "$work_dir/stream" 2>&1 &
listener=$!

last=
while IFS= read -r line; do
  last=$line
  case $line in
    "Listening for events"*)
      now=$(look)
      if [ -n "$now" ] && [ "$now" != "$start" ]; then report "changed while not connected: $now"; fi
      ;;
    "{"*) report "event: $line" ;;
  esac
done < "$work_dir/stream"
echo "not watching: the listener stopped. $last" >&2
exit 2

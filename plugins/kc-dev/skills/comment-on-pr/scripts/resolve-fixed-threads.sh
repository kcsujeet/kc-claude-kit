#!/usr/bin/env bash
# After the replies on your own pull request: resolves each review thread your reply says is fixed, and names the rest.
#
# Usage: resolve-fixed-threads.sh <pull request link>
#
# A thread is fixed when its last comment is yours and names a full commit SHA, which is how a fix is answered. Any other
# open thread is printed and left alone: one where you declined or asked something is for the reviewer to close, and one
# where they spoke last still needs your answer.
# Prints one line per open thread: "resolved", "left for the reviewer" or "needs an answer", then its place.
# Exits 0; 1 when a thread needs an answer or could not be resolved; 2 on a usage error, on someone else's pull request,
# or when GitHub cannot be read.
set -euo pipefail

script_name=$(basename "$0")
[[ "$#" -eq 1 && "$1" =~ ^https://github\.com/([^/]+)/([^/]+)/pull/([0-9]+) ]] ||
  { echo "usage: $script_name <pull request link>" >&2; exit 2; }
owner=${BASH_REMATCH[1]} repo=${BASH_REMATCH[2]} number=${BASH_REMATCH[3]}

# shellcheck disable=SC2016 # the dollar signs are GraphQL's
threads_query='query($owner: String!, $repo: String!, $number: Int!, $endCursor: String) {
  viewer { login }
  repository(owner: $owner, name: $repo) { pullRequest(number: $number) {
    author { login }
    reviewThreads(first: 100, after: $endCursor) {
      pageInfo { hasNextPage endCursor }
      nodes { id isResolved path line comments(last: 1) { nodes { body author { login } } } }
    }
  } }
}'
pages=$(gh api graphql --paginate -f query="$threads_query" -f owner="$owner" -f repo="$repo" -F number="$number") ||
  { echo "$script_name: GitHub could not be read" >&2; exit 2; }
jq -es '.[0].data | .viewer.login == .repository.pullRequest.author.login' <<< "$pages" > /dev/null ||
  { echo "$script_name: this is someone else's pull request; its threads are theirs to resolve" >&2; exit 2; }

status=0
while IFS=$'\t' read -r state id place; do
  if [ "$state" = fixed ]; then
    # shellcheck disable=SC2016
    if gh api graphql -f query='mutation($id: ID!) { resolveReviewThread(input: {threadId: $id}) { thread { isResolved } } }' -f id="$id" > /dev/null; then
      echo "resolved: $place"
    else
      echo "could not be resolved: $place"
      status=1
    fi
  elif [ "$state" = answered ]; then
    echo "left for the reviewer: $place"
  else
    echo "needs an answer: $place"
    status=1
  fi
done < <(jq -rs '.[0].data.viewer.login as $me | .[].data.repository.pullRequest.reviewThreads.nodes[]
  | select(.isResolved | not) | .comments.nodes[0] as $last
  | [(if $last.author.login != $me then "waiting" elif ($last.body | test("\\b[0-9a-f]{40}\\b")) then "fixed" else "answered" end),
     .id, "\(.path):\(.line // "outdated")"] | @tsv' <<< "$pages")
exit "$status"

#!/usr/bin/env bash
# Tests hooks/remind-to-watch.sh: posting on someone else's pull request gives the command that watches it, and
# nothing else does.
set -euo pipefail

plugin_dir="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=lib/assertions.sh
. "$plugin_dir/tests/lib/assertions.sh"

address=https://github.com/a/shop/pull/12

# run_hook <command> <output>
run_hook() {
  jq -n --arg command "$1" --arg output "$2" \
    '{hook_event_name: "PostToolUse", tool_input: {command: $command}, tool_response: {stdout: $output, stderr: "", interrupted: false}}' |
    bash "$plugin_dir/hooks/remind-to-watch.sh"
}

post='KC_POST_APPROVED=1 gh api repos/a/shop/pulls/12/reviews --input comments.json'
reminder=$(run_hook "$post" "{\"html_url\": \"$address#pullrequestreview-7\"}")
expect_eq "is given after the tool ran" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<< "$reminder")"
text=$(jq -r .hookSpecificOutput.additionalContext <<< "$reminder")
expect_contains "names the pull request GitHub answered with" "gh event listen --resource $address --event " "$text"
for event in head.changed review.submitted state.changed; do
  expect_contains "listens for $event" "com.github.pull_request.$event.v1" "$text"
done
expect_contains "takes the address from the command when the answer has none" "--resource $address " "$(run_hook "$post" "")"
expect_contains "a comment outside the diff is one too" "--resource $address " "$(run_hook 'KC_POST_APPROVED="1" gh api repos/a/shop/issues/12/comments -f body=Hi' "")"
unnamed='KC_POST_APPROVED=1 gh api "repos/{owner}/{repo}/pulls/12/reviews" --input comments.json'
answer=$(jq -n --arg url "$address#pullrequestreview-7" '{html_url: $url, body: "See https://github.com/a/shop/pull/99"}')
expect_contains "a link in the comment's text is not the address" "--resource $address " "$(run_hook "$unnamed" "$answer")"
expect_contains "a plain address in the answer counts" "--resource $address " "$(run_hook "$unnamed" "APPROVED $address#pullrequestreview-7")"
expect_contains "asks for the address when neither has it" "--resource <pull request url> " "$(run_hook "$unnamed" "")"
expect_eq "says nothing when a command only mentions the word" "" "$(run_hook 'git commit -m "Ask for KC_POST_APPROVED=1 first"' "$address")"
expect_eq "says nothing for reading reviews" "" "$(run_hook 'gh api repos/a/shop/pulls/12/reviews' "$address")"
expect_eq "says nothing for input that is not JSON" "" "$(echo nonsense | bash "$plugin_dir/hooks/remind-to-watch.sh")"

exit "$((failures > 0))"

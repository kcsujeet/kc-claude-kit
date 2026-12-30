#!/usr/bin/env bash
# Tests hooks/remind-to-watch.sh: opening a pull request, or posting on someone else's,
# gives the command that watches it, and nothing else does.
# shellcheck disable=SC2016 # the commands are text here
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

reminder=$(run_hook 'git push && gh pr create --title "Add a cart" --body-file body.md' "pushed"$'\n'"$address")
expect_eq "is given after the tool ran" PostToolUse "$(jq -r .hookSpecificOutput.hookEventName <<< "$reminder")"
text=$(jq -r .hookSpecificOutput.additionalContext <<< "$reminder")
expect_contains "names the new pull request" "watch-pr.sh\" \"$address\"" "$text"
expect_contains "opening one's own names Auto-fix" "Auto-fix" "$text"
expect_eq "your own pull request is not watched for your own commits" "" "$(grep -e --commits <<< "$text" || true)"
script=$(sed -nE 's/^bash "([^"]+)".*/\1/p' <<< "$text")
expect_eq "names a script that exists" yes "$([ -f "$script" ] && echo yes || echo "no: $script")"

expect_contains "takes the new address, not one printed before it" "\\\"$address\\\"" \
  "$(run_hook 'gh pr view 3 --json url --jq .url; gh pr create --fill' "https://github.com/a/shop/pull/3"$'\n'"$address")"
expect_eq "and not the one before" "" "$(run_hook 'gh pr view 3 --json url --jq .url; gh pr create --fill' "https://github.com/a/shop/pull/3"$'\n'"$address" | grep -e pull/3 || true)"
expect_eq "says nothing when opening it failed" "" \
  "$(run_hook 'gh pr create --fill' "a pull request for this branch already exists: $address")"
second=https://github.com/a/shop/pull/13
for command in 'gh pr new --fill' 'gh stack submit --auto' 'gh stack link one two' 'gh api repos/a/shop/pulls -f title=x -f head=cart -f base=main'; do
  expect_contains "it opens too: $command" "\\\"$address\\\"" "$(run_hook "$command" "$address")"
done
printed=$'✓ Created PR #12 (https://github.com/a/shop/pull/12) for one\n✓ Created PR #13 (https://github.com/a/shop/pull/13) for two (base: one)'
for command in 'gh stack submit --auto' 'gh stack link one two'; do
  made=$(run_hook "$command" "$printed")
  expect_eq "watches what gh stack says it created: $command" "2" "$(jq -r '.hookSpecificOutput.additionalContext' <<< "$made" | grep -cE 'watch-pr\.sh" "https://github\.com/a/shop/pull/1[23]"')"
done
for command in 'gh stack submit --auto' 'for b in one two; do gh pr create --head $b; done'; do
  both=$(run_hook "$command" "$address"$'\n'"$second")
  expect_contains "every address of: $command" "\\\"$address\\\"" "$both"
  expect_contains "and the second" "\\\"$second\\\"" "$both"
done
expect_contains "the API answers with JSON" "\\\"$address\\\"" "$(run_hook 'gh api repos/a/shop/pulls -f head=cart -f base=main' "{\"html_url\": \"$address\"}")"
expect_eq "a search for the words opens nothing" "" "$(run_hook 'rg "gh pr create" docs' "$address")"
expect_eq "says nothing for another command" "" "$(run_hook 'gh pr view --json url --jq .url' "$address")"
expect_eq "says nothing for input that is not JSON" "" "$(echo nonsense | bash "$plugin_dir/hooks/remind-to-watch.sh")"

post='KC_POST_APPROVED=1 gh api repos/a/shop/pulls/12/reviews --input comments.json'
text=$(run_hook "$post" "{\"html_url\": \"$address#pullrequestreview-7\"}" | jq -r .hookSpecificOutput.additionalContext)
expect_contains "a post names the pull request GitHub answered with" "watch-pr.sh\" \"$address\" --commits" "$text"
expect_eq "a post on someone else's does not name Auto-fix" "" "$(grep -e Auto-fix <<< "$text" || true)"
expect_contains "takes the address from the command when the answer has none" "\\\"$address\\\"" "$(run_hook "$post" "")"
expect_contains "a comment outside the diff is one too" "\\\"$address\\\"" "$(run_hook 'KC_POST_APPROVED="1" gh api repos/a/shop/issues/12/comments -f body=Hi' "")"
unnamed='KC_POST_APPROVED=1 gh api "repos/{owner}/{repo}/pulls/12/reviews" --input comments.json'
answer=$(jq -n --arg url "$address#pullrequestreview-7" '{html_url: $url, body: "See https://github.com/a/shop/pull/99"}')
expect_contains "a link in the comment's text is not the address" "\\\"$address\\\"" "$(run_hook "$unnamed" "$answer")"
expect_contains "a plain address in the answer counts" "\\\"$address\\\"" "$(run_hook "$unnamed" "APPROVED $address#pullrequestreview-7")"
expect_contains "asks for the address when neither has it" "\\\"<pull request url>\\\"" "$(run_hook "$unnamed" "")"
expect_eq "says nothing when a command only mentions the word" "" "$(run_hook 'git commit -m "Ask for KC_POST_APPROVED=1 first"' "$address")"
expect_eq "says nothing for reading reviews" "" "$(run_hook 'gh api repos/a/shop/pulls/12/reviews' "$address")"

for command in 'for n in 1 2; do KC_MERGE_APPROVED=1 gh pr merge $n; done' 'if true; then KC_MERGE_APPROVED=1 gh pr merge 5; fi' 'KC_MERGE_APPROVED=1 gh pr merge 5 --squash' 'GH_TOKEN=x KC_MERGE_APPROVED=1 KC_STACK_SPLIT=1 gh pr merge 5' 'git fetch && KC_MERGE_APPROVED="1" gh stack merge 12 --yes'; do
  expect_contains "a merge asks for the check in production: $command" "check the change in production" "$(run_hook "$command" "")"
done
for command in 'gh pr merge 5' 'KC_MERGE_APPROVED=1 gh pr merge --help' 'KC_MERGE_APPROVED=1 gh pr merge 5 --disable-auto' 'echo "KC_MERGE_APPROVED=1 gh pr merge 5"' 'gh pr close 5'; do
  expect_eq "no merge, no word of it: $command" "" "$(run_hook "$command" "")"
done

exit "$((failures > 0))"

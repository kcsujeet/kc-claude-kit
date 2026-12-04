#!/usr/bin/env bash
# Tests scripts/guard-review-walk.sh (PreToolUse on Bash and Agent): while the saved review's walk
# receipt fails, a command that runs verify-topic-blocks.sh is denied, and so is a reviewer dispatch
# (§G8: the walk comes before any topic is graded); a full receipt, a diff with nothing to walk (docs,
# locale text), any other command and any other agent pass. It is not a Stop hook: a reply is never blocked here,
# because by then the person has read it (a Stop payload prints nothing).
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
guard="$(dirname "$tests_dir")/scripts/guard-review-walk.sh"
require_jq

# Only this test's saved reviews may be found.
TMPDIR=$work_dir/tmp
mkdir -p "$TMPDIR"
export TMPDIR
review=$TMPDIR/kc-review-abc123
# The session runs in a checkout that holds the review's head commit.
repo_dir=$work_dir/repo
mkdir -p "$repo_dir"
git -C "$repo_dir" init -q
git -C "$repo_dir" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
head_sha=$(git -C "$repo_dir" rev-parse HEAD)
cd "$repo_dir"

# Saves a review the way gather-review.sh does, changing <path>.
write_review() {
  mkdir -p "$review"
  printf -- '--- a/%s\n+++ b/%s\n@@ -0,0 +1 @@\n+x\n' "$1" "$1" > "$review/review.diff"
  printf '%s\n' "$1" > "$review/changed-files.txt"
  printf 'HEAD_SHA=%s\nPR=12\nURL=https://github.com/acme/shop/pull/12\n' "$head_sha" > "$review/meta.env"
}

# Runs the guard on the PreToolUse <payload>; prints deny or allow, and keeps the reply in last-output.
run_payload() {
  local guard_output
  guard_output=$(printf '%s' "$1" | bash "$guard")
  printf '%s' "$guard_output" > "$work_dir/last-output"
  if printf '%s' "$guard_output" | grep -q '"permissionDecision":"deny"'; then echo deny; else echo allow; fi
}

# Runs the guard on a PreToolUse Agent payload of <subagent type> with <prompt>.
run_agent() {
  run_payload "$(jq -cn --arg type "$1" --arg prompt "$2" '{session_id: "s", hook_event_name: "PreToolUse", tool_name: "Agent", tool_input: {subagent_type: $type, prompt: $prompt, description: "x"}}')"
}

# Runs the guard on a PreToolUse Bash payload for <command>.
run_bash_command() {
  run_payload "$(jq -cn --arg command "$1" '{session_id: "s", hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: {command: $command}}')"
}

write_review app/models/order.rb
rm -f "$review/walk-receipt.tsv"
expect_eq "no receipt: the verification record is held" deny "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"
expect_contains "the denial names the unwalked item" "walk-item app/models/order.rb" "$(cat "$work_dir/last-output")"
expect_contains "the denial says to walk first" "walk-receipt.tsv" "$(cat "$work_dir/last-output")"
expect_eq "no receipt: other commands still run" allow "$(run_bash_command "bash scripts/select-topics.sh review.diff files.txt")"
expect_eq "no receipt: a Stop payload with a verdict prints nothing" "" "$(jq -cn '{session_id: "s", hook_event_name: "Stop", last_assistant_message: "### Review: x\n**Verdict:** PASSED"}' | bash "$guard")"
expect_eq "§G8 no receipt: a reviewer dispatch is held" deny "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"
expect_contains "the reviewer denial says the walk comes first" "before any topic is graded" "$(cat "$work_dir/last-output")"
expect_eq "no receipt: the fallback agent told to read the reviewer is held" deny "$(run_agent general-purpose "Read plugins/kc-reviewer/agents/reviewer.md and follow it for clarity")"
expect_eq "no receipt: another agent is not held" allow "$(run_agent Explore "find the order model")"
expect_eq "no receipt: another agent that only names the reviewer file is not held" allow "$(run_agent Explore "fix a typo in agents/reviewer.md")"
expect_eq "no receipt: a general-purpose agent that does not name the reviewer file is not held" allow "$(run_agent general-purpose "find the order model")"
expect_eq "no receipt: an untyped agent told to read the reviewer is held" deny "$(run_payload "$(jq -cn '{session_id: "s", hook_event_name: "PreToolUse", tool_name: "Agent", tool_input: {prompt: "Read agents/reviewer.md and grade naming"}}')")"
mkdir -p "$repo_dir/.claude"
printf 'eval sandbox, no browser\n' > "$repo_dir/.claude/walk-unavailable.txt"
expect_eq "walk unavailable with a reason: the reviewer dispatches" allow "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"
expect_eq "walk unavailable with a reason: the verification record dispatches" allow "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"
printf 'no browser here\n' > "$repo_dir/.claude/walk-unavailable.txt"
expect_eq "walk unavailable with exactly three words: the reviewer dispatches" allow "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"
printf 'no browser\n' > "$repo_dir/.claude/walk-unavailable.txt"
expect_eq "walk unavailable with under three words: the reviewer is still held" deny "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"
printf 'eval sandbox, no browser\n' > "$repo_dir/.claude/walk-unavailable.txt"
git -C "$repo_dir" add .claude/walk-unavailable.txt
expect_eq "walk unavailable but committed to the repo: the reviewer is still held" deny "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"
git -C "$repo_dir" rm -q --cached .claude/walk-unavailable.txt
rm -rf "$repo_dir/.claude"
expect_eq "no receipt: another tool is not held" allow "$(jq -cn '{session_id: "s", hook_event_name: "PreToolUse", tool_name: "Read", tool_input: {file_path: "x"}}' | bash "$guard" | grep -q deny && echo deny || echo allow)"

printf 'app/models/order.rb\tcreated an order with a free item\tno evidence\tstates: empty cart; two items\n' > "$review/walk-receipt.tsv"
expect_eq "a receipt line with no evidence: the dispatch is denied" deny "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"

printf 'env\tbin/review-env up\tGET /health 200\napp/models/order.rb\tcreated an order with a free item, total 0\tPOST /orders 201\tstates: empty cart; two items\n' > "$review/walk-receipt.tsv"
expect_eq "full receipt: the verification record dispatches" allow "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"
expect_eq "full receipt: the reviewer dispatches" allow "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"

# §V11: with the review's uses.txt, an item whose consumers the receipt does not walk holds the verdict.
printf 'name Order (definition, app/models/order.rb): 1 uses\n  app/services/checkout.rb:12: Order.create(params)\ntests: 0\nsummary: 1 names, 1 uses, 0 test files\n' > "$review/uses.txt"
expect_eq "§V11 consumers: the verification record's dispatch is denied" deny "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"
printf 'env\tbin/review-env up\tGET /health 200\napp/models/order.rb\tcreated an order with a free item, total 0\tPOST /orders 201\tstates: empty cart; two items\tconsumers: app/services/checkout.rb: omitted the discount; before on; after off\n' > "$review/walk-receipt.tsv"
rm -f "$review/uses.txt"

write_review docs/notes.md
rm -f "$review/walk-receipt.tsv"
expect_eq "nothing to walk: the dispatch goes through with no receipt" allow "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"
expect_eq "nothing to walk (docs): the reviewer dispatches with no receipt" allow "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"
write_review config/locales/en.json
rm -f "$review/walk-receipt.tsv"
expect_eq "nothing to walk (locale text only): the reviewer dispatches with no receipt" allow "$(run_agent kc-reviewer:reviewer "Grade naming for the diff")"

rm -rf "$review"
expect_eq "no saved review: the dispatch goes through" allow "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"

write_review app/models/order.rb
other=$work_dir/other-review
mkdir -p "$other"
cp "$review/review.diff" "$review/changed-files.txt" "$other/"
printf 'env\tbin/review-env up\tGET /health 200\napp/models/order.rb\tcreated an order\tPOST /orders 201\tstates: empty cart; two items\n' > "$other/walk-receipt.tsv"
expect_eq "KC_REVIEW_DIR names the review to check" allow "$(KC_REVIEW_DIR=$other run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"

# Another session's review, gathered in another repo, never holds this session's dispatches.
rm -f "$review/walk-receipt.tsv"
other_repo=$work_dir/other-repo
mkdir -p "$other_repo"
git -C "$other_repo" init -q
expect_eq "another repo's unwalked review: the dispatch there goes through" allow "$(cd "$other_repo" && run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"
expect_eq "outside any checkout: the dispatch goes through" allow "$(cd "$work_dir" && run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"
expect_eq "the review's own repo: the dispatch is still denied" deny "$(run_bash_command "bash scripts/verify-topic-blocks.sh round-1 .")"

# A session started outside the repo: the review folder the action names is the one checked.
expect_eq "outside any checkout: a reviewer dispatch naming the review folder is held" deny "$(cd "$work_dir" && run_agent kc-reviewer:reviewer "DIFF_FILE=$review/review.diff, grade naming")"
expect_eq "outside any checkout: verify-topic-blocks.sh on the review folder is held" deny "$(cd "$work_dir" && run_bash_command "bash scripts/verify-topic-blocks.sh $review .")"
printf 'env\tbin/review-env up\tGET /health 200\napp/models/order.rb\tcreated an order\tPOST /orders 201\tstates: empty cart; two items\n' > "$review/walk-receipt.tsv"
walked_review=$TMPDIR/kc-review-walked
mkdir -p "$walked_review"
cp "$review/review.diff" "$review/changed-files.txt" "$review/walk-receipt.tsv" "$walked_review/"
unwalked_review=$TMPDIR/kc-review-unwalked
mkdir -p "$unwalked_review"
cp "$review/review.diff" "$review/changed-files.txt" "$unwalked_review/"
expect_eq "a dispatch naming a walked review first and an unwalked one second is held" deny "$(cd "$work_dir" && run_agent kc-reviewer:reviewer "earlier $walked_review/review.diff, now grade $unwalked_review/review.diff")"
expect_contains "the denial names the unwalked review folder" "[$unwalked_review] " "$(cat "$work_dir/last-output")"
rm -rf "$walked_review" "$unwalked_review"
expect_eq "outside any checkout: the walked review named by the dispatch goes through" allow "$(cd "$work_dir" && run_agent kc-reviewer:reviewer "DIFF_FILE=$review/review.diff, grade naming")"

finish

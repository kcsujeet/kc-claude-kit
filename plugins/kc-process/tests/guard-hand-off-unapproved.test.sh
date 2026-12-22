#!/usr/bin/env bash
# Tests scripts/guard-hand-off.sh's last net: the first push of a branch that holds changes with no approved plan
# (kc-engineer's guard-shape.sh unapproved) is refused whatever the record says, with the files listed. The edit
# guards read command text, so a file a script wrote gets past them. Real repos, a bare repo as the remote.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
# shellcheck source=lib/process-plan.sh
. "$tests_dir/lib/process-plan.sh"
require_jq
export KC_SELF_CORRECT_DIR="$work_dir/self-correct" KC_READY_DIR="$work_dir/ready"
mkdir -p "$KC_SELF_CORRECT_DIR" "$KC_READY_DIR"

git init -q --bare -b main "$work_dir/origin.git"
repo="$work_dir/repo"
git init -q -b main "$repo"
git -C "$repo" remote add origin "$work_dir/origin.git"
printf 'orders\n' > "$repo/orders.txt"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
run_git_in "$repo" push -q origin main
git -C "$repo" remote set-head origin main >/dev/null
run_git_in "$repo" checkout -q -b abc-1-feature

transcript="$work_dir/transcript.jsonl"
approve() { write_approved_plan "$repo" "$transcript" orders review 1; }
drop_plan() { rm -rf "$(git -C "$repo" rev-parse --path-format=absolute --git-path kc-shape)"; }
verdict() { expect_hook_verdict "$scripts/guard-hand-off.sh" "$1" "$2" "$3" "$repo" "$transcript"; }
# mark_reviewed: a clean record and a pass receipt for HEAD, so only the plan is in question.
mark_reviewed() {
  local tree sha
  tree=$(git -C "$repo" rev-parse 'HEAD^{tree}')
  sha=$(git -C "$repo" rev-parse HEAD)
  printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"
  printf 'sha=%s\nrounds=1\nopen=0\nclean=yes\n' "$sha" > "$KC_READY_DIR/$sha"
}

approve
printf 'one more order\n' >> "$repo/orders.txt"
run_git_in "$repo" commit -q -am work
mark_reviewed
verdict allow "allowed: the first push with the plan approved" "git push -u origin abc-1-feature"
drop_plan
verdict deny "blocked: the first push of changes with no approved plan, whatever the record says" "git push -u origin abc-1-feature"
expect_contains "the block lists the files the push holds" "orders.txt" "$last_hook_output"
expect_contains "the block says to explain to the person" "Tell the person how each file changed" "$last_hook_output"
expect_contains "the block says other routes are caught" "Don't work around this. Any other route is caught." "$last_hook_output"
verdict allow "allowed: the person's skip" "KC_READY_SKIP=1 git push -u origin abc-1-feature"
approve
printf 'x\n' > "$repo/elsewhere.txt"
run_git_in "$repo" add elsewhere.txt
run_git_in "$repo" commit -q -m elsewhere
mark_reviewed
verdict deny "blocked: a file outside the approved paths" "git push -u origin abc-1-feature"

# A version bump alone is not a change that needs a plan.
run_git_in "$repo" checkout -q -B abc-2-bump main
mkdir -p "$repo/plugins/p/.claude-plugin"
printf '{"version": "1.0.0"}\n' > "$repo/plugins/p/.claude-plugin/plugin.json"
run_git_in "$repo" add plugins
run_git_in "$repo" commit -q -m bump
drop_plan
mark_reviewed
verdict allow "allowed: a version bump alone" "git push -u origin abc-2-bump"

# The branch is on its remote: only the first push asks for the plan.
run_git_in "$repo" checkout -q abc-1-feature
mark_reviewed
run_git_in "$repo" push -q origin abc-1-feature
drop_plan
verdict allow "allowed: a later push of a branch the remote has" "git push"

finish

#!/usr/bin/env bash
# Tests that a guard judges what a command does, not the words in it: text that only names a guarded command (printed,
# searched for) passes, and the same command run, or fed to a shell, is still blocked.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
require_jq
scripts="$(dirname "$tests_dir")/scripts"
export KC_READY_DIR="$work_dir/receipts" KC_SELF_CORRECT_DIR="$work_dir/records"
mkdir -p "$KC_READY_DIR" "$KC_SELF_CORRECT_DIR" "$work_dir/gh"
use_gh_fixtures "$work_dir/gh"
printf '{"login":"me"}\n' > "$work_dir/gh/user.json"
printf '{"headRefOid":"%040d","author":{"login":"me"},"baseRefName":"main","statusCheckRollup":[]}\n' 1 > "$work_dir/gh/pr.json"
printf 'pr view 7 --json headRefOid,author,baseRefName,statusCheckRollup\tpr.json\napi user\tuser.json\n' > "$work_dir/gh/routes.tsv"
repo="$work_dir/repo"
git init -q -b main "$repo"
git init -q --bare "$repo.git"
git -C "$repo" remote add origin "$repo.git"
run_git_in "$repo" commit -q --allow-empty -m base
git -C "$repo" push -q origin main
run_git_in "$repo" checkout -q -b sale-badge
seq 400 > "$repo/cart.sh"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m badge

# get_verdict <guard> <command>: allow or deny.
get_verdict() {
  local output
  output=$(jq -nc --arg command "$2" --arg cwd "$repo" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, tool_input: {command: $command}}' | bash "$scripts/$1" 2>/dev/null)
  if grep -q '"permissionDecision":"deny"' <<< "$output"; then echo deny; else echo allow; fi
}
expect_eq "a merge is blocked" deny "$(get_verdict guard-merge.sh 'gh pr merge 7 --squash')"
expect_eq "a merge named in printed text is not a merge" allow "$(get_verdict guard-merge.sh 'echo "then run gh pr merge 7 --squash"')"
expect_eq "nor one searched for" allow "$(get_verdict guard-merge.sh "grep -rn 'gh pr merge 7' docs")"
expect_eq "printed text fed to a shell is a merge" deny "$(get_verdict guard-merge.sh 'echo "gh pr merge 7 --squash" | bash')"
# shellcheck disable=SC2016 # the command under test holds the substitution
expect_eq "so is one inside a command substitution" deny "$(get_verdict guard-merge.sh 'echo "$(gh pr merge 7 --squash)"')"
expect_eq "and one after a printed line" deny "$(get_verdict guard-merge.sh 'echo "merging" && gh pr merge 7 --squash')"
expect_eq "nor is one in a note a command writes" allow "$(get_verdict guard-merge.sh $'cat > notes.md <<EOF\ngh pr merge 7 --squash\nEOF')"
expect_eq "a written script that is then run is a merge" deny "$(get_verdict guard-merge.sh $'cat > ship.sh <<EOF\ngh pr merge 7 --squash\nEOF\nbash ship.sh')"
expect_eq "so is one a shell reads" deny "$(get_verdict guard-merge.sh $'bash <<EOF\ngh pr merge 7 --squash\nEOF')"
expect_eq "one substituted into the written text" deny "$(get_verdict guard-merge.sh $'cat > notes.md <<EOF\n$(gh pr merge 7 --squash)\nEOF')"
expect_eq "and one after the note" deny "$(get_verdict guard-merge.sh $'cat > notes.md <<EOF\nsome notes\nEOF\ngh pr merge 7 --squash')"
# Text that is written or sent somewhere and may then run is judged as a command, whatever runs it.
merge='gh pr merge 7 --squash'
# shellcheck disable=SC2016 # the command under test holds the substitution
for runner in "> m.sh; bash m.sh" "> m.sh && . m.sh" "> m.sh; chmod +x m.sh && ./m.sh" "> m.sh; X=1 /tmp/m.sh" "| tee m.sh; zsh m.sh" "|& bash" "| env X=1 bash" "| command bash" "| dash" "| ksh" "| xargs -I{} sh -c {}" "> m.mk; make -f m.mk" '> m.sh; echo "$(bash m.sh)"'; do
  expect_eq "printed text that then runs is a merge: $runner" deny "$(get_verdict guard-merge.sh "echo '$merge' $runner")"
done
expect_eq "so is text eval is given" deny "$(get_verdict guard-merge.sh "eval '$merge'")"
expect_eq "and a search that runs a command per file" deny "$(get_verdict guard-merge.sh "rg --pre '$merge' total")"
for runner in './ship.sh' 'X=1 ./ship.sh' 'python3 ship.sh' 'node ship.sh' 'chmod +x ship.sh; ./ship.sh'; do
  expect_eq "a written script that is then run is a merge: $runner" deny "$(get_verdict guard-merge.sh "$(printf 'cat > ship.sh <<EOF\n%s\nEOF\n%s' "$merge" "$runner")")"
done
expect_eq "so is one a versioned interpreter reads" deny "$(get_verdict guard-merge.sh "$(printf "python3.12 - <<'EOF'\nrun('%s')\nEOF" "$merge")")"
# A << that opens no heredoc hides nothing after it.
# shellcheck disable=SC2016 # the command under test holds the arithmetic
for opener in 'echo "<<EOF"' 'true # <<EOF' 'echo $((1<<EOF))' 'echo "<<A" <<EOF'; do
  expect_eq "a merge after a << that opens nothing is seen: $opener" deny "$(get_verdict guard-merge.sh "$(printf '%s\n%s\nEOF\n%s\nA' "$opener" "$merge" "$merge")")"
done
# Text that goes nowhere, or only to a command that cannot run it, stays a mention.
for mention in "npm test; echo 'then $merge'" "npm test | tail -5; echo 'then $merge'" "echo 'then $merge' >&2; npm test" "echo 'then $merge' | tee notes.md | head -3" "printf '%s' 'bash it, then $merge' > notes.md; git status"; do
  expect_eq "text that cannot run is a mention: $mention" allow "$(get_verdict guard-merge.sh "$mention")"
done
# shellcheck disable=SC2016 # the command under test holds the substitution
expect_eq "nor is one in a comment's body" allow "$(get_verdict guard-merge.sh "$(printf 'gh pr comment 7 --body "$(cat <<'"'EOF'"'\nIt'"'"'s ready; then %s\nEOF\n)"' "$merge")")"

expect_eq "a first push is blocked" deny "$(get_verdict guard-hand-off.sh 'git push -u origin sale-badge')"
expect_eq "opening a pull request searched for is not opening one" allow "$(get_verdict guard-hand-off.sh 'rg "gh pr create" docs')"
expect_eq "nor is marking one ready, in a note" allow "$(get_verdict guard-hand-off.sh "printf '%s' 'gh pr ready 7' > notes.txt")"

finish

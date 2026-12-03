#!/usr/bin/env bash
# PreToolUse hook (Bash, Agent): no reviewer dispatch and no verification record while the review's
# walk receipt fails.
# kc-reviewer:code-review's walk rule says every behaviour a diff changes is seen on its QA surface (browser,
# API, terminal, unit) before the verdict; guard-github-post.sh already refuses to post or approve
# such a review, and verify-topic-blocks.sh, whose passing output is the review's verification record,
# is the last step before the verdict, so holding it holds the verdict at the action that leads to
# it. A verdict can still be typed with neither, so the first step after topic selection is held too:
# dispatching the reviewer agent (`kc-reviewer:reviewer`, or the fallback agent told to read
# agents/reviewer.md). The walk then comes before any topic is graded, as Step 2 orders it. A diff
# with nothing to walk (`WALK=not-required`: docs, locale text, tests only) is never held.
# The check ran at Stop before; a Stop hook runs after the reply was read, so it only showed a
# second copy.
#
# The review is the `$KC_REVIEW_DIR` folder, or else the saved review folder the command or the
# dispatch prompt names (a kc-review-* path), so a session started outside the repo is held too, or
# else the newest saved `${TMPDIR:-/tmp}/kc-review-*`
# folder from the last day (gather-review.sh; lib/review-dir.sh) whose head commit is in the git
# checkout the session runs in (the payload's cwd), so another session's review in another repo
# never holds this one's dispatches. select-topics.sh is run on its diff, and check-walk-receipt.sh
# on its walk-receipt.tsv. While that check fails, a Bash command that runs verify-topic-blocks.sh is
# denied, and so is a reviewer dispatch, so the walk comes first. The report's shape (§G6), its confirmed findings (§G7) and the
# rule that the walk is never offered are checked where the report is posted (guard-github-post.sh).
# Everything the guard can't read (no jq, no review folder, select-topics.sh failing) lets the
# action through: it never blocks what it can't read. Always exits 0.
# Hook schema: https://code.claude.com/docs/en/hooks
set -u

# shellcheck source=lib/review-dir.sh
. "$(dirname "$0")/lib/review-dir.sh"

# Prints check-walk-receipt.sh's problems for the saved review; nothing when it passes or can't run.
get_walk_problems() {
  local scripts_dir review_dir selected uses_file
  scripts_dir=$(dirname "$0")
  review_dir=$(session_review_dir)
  has_review_files "$review_dir" || return 0
  selected=$(mktemp)
  if bash "$scripts_dir/select-topics.sh" "$review_dir/review.diff" "$review_dir/changed-files.txt" . > "$selected" 2>/dev/null; then
    uses_file=$review_dir/uses.txt
    [ -r "$uses_file" ] || uses_file=""
    bash "$scripts_dir/check-walk-receipt.sh" "$selected" "$review_dir/walk-receipt.tsv" "$uses_file" 2>&1 | tr '\n' ' ' | cut -c1-600
  fi
  rm -f "$selected"
}

# Prints the saved review folder <text> names (a kc-review-* path); nothing when it names none.
named_review_dir() {
  local named
  named=$(printf '%s' "$1" | grep -oE '/[^[:space:]"`=,]*kc-review-[A-Za-z0-9._-]+' | head -n 1)
  has_review_files "$named" && printf '%s' "$named"
  return 0
}

# Prints $KC_REVIEW_DIR, or the review folder the action names, or the newest saved review gathered
# from the session's checkout.
session_review_dir() {
  local found
  if [ -n "${KC_REVIEW_DIR:-}" ]; then printf '%s' "$KC_REVIEW_DIR"; return 0; fi
  found=$(named_review_dir "$action_text")
  if [ -n "$found" ]; then printf '%s' "$found"; return 0; fi
  found=$(find_review_dir "" "")
  [ -n "$found" ] && review_belongs_to "$found" "$session_cwd" && printf '%s' "$found"
  return 0
}

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
session_cwd=$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$session_cwd" ] || session_cwd=$PWD
[ "$(printf '%s' "$payload" | jq -r '.hook_event_name // empty' 2>/dev/null)" = PreToolUse ] || exit 0
tool_name=$(printf '%s' "$payload" | jq -r '.tool_name // empty' 2>/dev/null)
case "$tool_name" in
  Bash)
    action_text=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
    printf '%s' "$action_text" | grep -Eq '(^|[^[:alnum:]_.-])verify-topic-blocks\.sh([^[:alnum:]_.-]|$)' || exit 0
    held_action="the verification record cannot be made yet (it audits the walk receipt)"
    ;;
  Agent|Task)
    action_text=$(printf '%s' "$payload" | jq -r '.tool_input.prompt // empty' 2>/dev/null)
    subagent=$(printf '%s' "$payload" | jq -r '.tool_input.subagent_type // empty' 2>/dev/null)
    if [ "$subagent" != kc-reviewer:reviewer ] && ! printf '%s' "$action_text" | grep -q 'agents/reviewer\.md'; then exit 0; fi
    held_action="the reviewer cannot be dispatched yet: the walk comes before any topic is graded (code-review Step 2)"
    ;;
  *) exit 0 ;;
esac

problems=$(get_walk_problems)
[ -n "$problems" ] || exit 0
walk_steps="Walk each changed behaviour on its QA surface (browser, API, terminal, unit), as every audience that can reach it (signed out too for a public path, replaying each write with another record's id and again with the same id), and write one line per walk-item to walk-receipt.tsv beside review.diff: path, what was seen, evidence (the surface's evidence: browser a screenshot or recording path, api a curl request and its saved response, terminal or unit a run transcript, exit 0: run.txt)."
block_reason="Blocked by the kc-reviewer plugin: the review has items it has not walked, so $held_action. $walk_steps Then run it again. $problems"
printf '%s' "$block_reason" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
exit 0

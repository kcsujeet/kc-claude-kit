#!/usr/bin/env bash
# PreToolUse hook (Bash, Agent, Task): holds the steps that lead to a review's verdict while its walk
# receipt fails, so every behaviour the diff changes is walked before any topic is graded
# (kc-reviewer:code-review Step 2). Two steps are held:
#   - dispatching the reviewer agent: `kc-reviewer:reviewer`, or a general-purpose (or untyped) agent
#     told to read agents/reviewer.md (the fallback);
#   - a Bash command that runs verify-topic-blocks.sh, whose output is the verification record.
# A diff with nothing to walk (`WALK=not-required`: docs, locale text, tests only) is never held, nor a
# checkout whose untracked .claude/walk-unavailable.txt says why it cannot walk (see below).
# Runs before the action: a Stop hook would run after the reply was read.
#
# The reviews checked, in order of precedence:
#   1. the `$KC_REVIEW_DIR` folder;
#   2. every saved review folder the command or prompt names (a kc-review-* path), so a session
#      started outside the repo is held too;
#   3. the newest saved `${TMPDIR:-/tmp}/kc-review-*` folder from the last day (lib/review-dir.sh)
#      whose head commit is in the session's checkout, so another repo's review never holds it.
# For each, select-topics.sh runs on its diff and check-walk-receipt.sh on its walk-receipt.tsv.
# guard-github-post.sh checks the report's shape and findings where it is posted.
# What the guard can't read (no jq, no review folder, select-topics.sh failing) lets the action
# through. Always exits 0.
# Hook schema: https://code.claude.com/docs/en/hooks
set -u

# shellcheck source=lib/review-dir.sh
. "$(dirname "$0")/lib/review-dir.sh"

# Prints check-walk-receipt.sh's problems for the saved review <dir>; nothing when it passes or can't run.
get_walk_problems() {
  local review_dir=$1 scripts_dir selected uses_file
  scripts_dir=$(dirname "$0")
  has_review_files "$review_dir" || return 0
  selected=$(mktemp)
  if bash "$scripts_dir/select-topics.sh" "$review_dir/review.diff" "$review_dir/changed-files.txt" . > "$selected" 2>/dev/null; then
    uses_file=$review_dir/uses.txt
    [ -r "$uses_file" ] || uses_file=""
    bash "$scripts_dir/check-walk-receipt.sh" "$selected" "$review_dir/walk-receipt.tsv" "$uses_file" 2>&1 | tr '\n' ' ' | cut -c1-600
  fi
  rm -f "$selected"
}

# Prints each saved review folder <text> names (kc-review-* paths), one per line.
get_named_review_dirs() {
  local named_dir
  printf '%s' "$1" | grep -oE '/[^[:space:]"`=,]*kc-review-[A-Za-z0-9._-]+' | sort -u | while IFS= read -r named_dir; do
    has_review_files "$named_dir" && printf '%s\n' "$named_dir"
  done
  return 0
}

# Prints the reviews this action concerns, one per line, by the precedence in the header.
get_session_review_dirs() {
  local named_dirs newest_dir
  if [ -n "${KC_REVIEW_DIR:-}" ]; then printf '%s\n' "$KC_REVIEW_DIR"; return 0; fi
  named_dirs=$(get_named_review_dirs "$action_text")
  if [ -n "$named_dirs" ]; then printf '%s\n' "$named_dirs"; return 0; fi
  newest_dir=$(find_review_dir "" "")
  [ -n "$newest_dir" ] && review_belongs_to "$newest_dir" "$session_cwd" && printf '%s\n' "$newest_dir"
  return 0
}

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
session_cwd=$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$session_cwd" ] || session_cwd=$PWD
# A checkout that has no way to walk (an eval sandbox with no browser and no installed app) says why
# in an untracked .claude/walk-unavailable.txt, three or more words; a tracked one would switch the
# walk off for everyone, so it is ignored. guard-github-post.sh does not read it: a post of the
# verdict stays held while the walk receipt fails.
walk_unavailable_file=$session_cwd/.claude/walk-unavailable.txt
min_reason_words=3
if [ -f "$walk_unavailable_file" ] && [ "$(wc -w < "$walk_unavailable_file")" -ge "$min_reason_words" ] \
  && ! git -C "$session_cwd" ls-files --error-unmatch .claude/walk-unavailable.txt >/dev/null 2>&1; then
  exit 0
fi
[ "$(printf '%s' "$payload" | jq -r '.hook_event_name // empty' 2>/dev/null)" = PreToolUse ] || exit 0
tool_name=$(printf '%s' "$payload" | jq -r '.tool_name // empty' 2>/dev/null)
case "$tool_name" in
  Bash)
    action_text=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
    printf '%s' "$action_text" | grep -Eq '(^|[^[:alnum:]_.-])verify-topic-blocks\.sh([^[:alnum:]_.-]|$)' || exit 0
    held_reason="the verification record cannot be made yet (it audits the walk receipt)"
    ;;
  Agent|Task)
    action_text=$(printf '%s' "$payload" | jq -r '.tool_input.prompt // empty' 2>/dev/null)
    subagent_type=$(printf '%s' "$payload" | jq -r '.tool_input.subagent_type // empty' 2>/dev/null)
    is_reviewer_dispatch=false
    case "$subagent_type" in
      kc-reviewer:reviewer) is_reviewer_dispatch=true ;;
      ""|general-purpose) printf '%s' "$action_text" | grep -q 'agents/reviewer\.md' && is_reviewer_dispatch=true ;;
    esac
    [ "$is_reviewer_dispatch" = true ] || exit 0
    held_reason="the reviewer cannot be dispatched yet: the walk comes before any topic is graded (code-review Step 2)"
    ;;
  *) exit 0 ;;
esac

problems=""
while IFS= read -r review_dir; do
  review_problems=$(get_walk_problems "$review_dir")
  [ -z "$review_problems" ] || problems="$problems [$review_dir] $review_problems"
done < <(get_session_review_dirs)
[ -n "$problems" ] || exit 0
walk_steps="Walk each changed behaviour on its QA surface (browser, API, terminal, unit), as every audience that can reach it (signed out too for a public path, replaying each write with another record's id and again with the same id), and write one line per walk-item to walk-receipt.tsv beside review.diff: path, what was seen, evidence (the surface's evidence: browser a screenshot or recording path, api a curl request and its saved response, terminal or unit a run transcript, exit 0: run.txt)."
block_reason="Blocked by the kc-reviewer plugin: the review has items it has not walked, so $held_reason. $walk_steps Then run it again. $problems"
printf '%s' "$block_reason" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
exit 0

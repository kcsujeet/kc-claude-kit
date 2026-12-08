#!/usr/bin/env bash
# PreToolUse hook (Write, Edit, MultiEdit, Bash): QA walks once, after the review is settled
# (kc-reviewer:code-review §G8). A walk receipt (walk-receipt.tsv) written into a round of a
# kc-process:self-correct pass (a `round-<k>` folder) is refused until the content has a clean record:
# `self-correct-record.sh check <tree> --clean`, the tree being the session checkout's working tree
# (tree-hash.sh). A walk run while a finding or a decision is still open walks code the next fix
# changes, so it is walked again.
#
# A standalone review (a teammate's PR, a review on request: no pass folder, no record) walks after its
# report, so its receipt is never held here; guard-github-post.sh holds the post until the receipt passes.
# A receipt is written by the Write, Edit or MultiEdit tool on a path ending walk-receipt.tsv, or by a
# Bash command that names walk-receipt.tsv after a redirection, tee, cp or mv.
# What the guard can't read (no jq, no kc-process plugin, no git checkout) lets the action through.
# Always exits 0. Hook schema: https://code.claude.com/docs/en/hooks
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"

readonly RECEIPT_NAME=walk-receipt.tsv

# Prints the walk receipt path the action writes, or nothing.
get_receipt_path() {
  local file_path command
  case "$tool_name" in
    Write | Edit | MultiEdit)
      file_path=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
      [ "$(basename "$file_path")" != "$RECEIPT_NAME" ] || printf '%s\n' "$file_path"
      ;;
    Bash)
      command=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
      printf '%s' "$command" | grep -Eq "(>>?|tee( -a)?|cp|mv)[[:space:]]+[^;&|]*$RECEIPT_NAME" || return 0
      printf '%s' "$command" | grep -oE "[^[:space:]\"'<>|;&]*$RECEIPT_NAME" | tail -n 1
      ;;
  esac
  return 0
}

# True when <dir> is a round of a self-correct pass.
is_pass_round() {
  basename "$1" | grep -Eqx 'round-[0-9]+'
}

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
[ "$(printf '%s' "$payload" | jq -r '.hook_event_name // empty' 2>/dev/null)" = PreToolUse ] || exit 0
tool_name=$(printf '%s' "$payload" | jq -r '.tool_name // empty' 2>/dev/null)
session_cwd=$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$session_cwd" ] || session_cwd=$PWD

receipt_path=$(get_receipt_path)
[ -n "$receipt_path" ] || exit 0
case "$receipt_path" in /*) ;; *) receipt_path=$session_cwd/$receipt_path ;; esac
is_pass_round "$(dirname "$receipt_path")" || exit 0

process_root=$(kit_plugin_root kc-process) || exit 0
record_script=$process_root/scripts/self-correct-record.sh
[ -f "$record_script" ] || exit 0
tree=$(cd "$session_cwd" 2>/dev/null && bash "$scripts_dir/tree-hash.sh" 2>/dev/null) || exit 0
(cd "$session_cwd" && bash "$record_script" check "$tree" --clean) >/dev/null 2>&1 && exit 0

block_reason="Blocked by the kc-reviewer plugin: QA walks once, after the review is settled (code-review §G8), and this content (tree $tree) has no clean kc-process:self-correct record, so a finding or a decision is still open. Finish the rounds, write the record (self-correct-record.sh write), then walk the finished change and write $RECEIPT_NAME. A walk finding is fixed and settled in final.txt; a product call goes to the person first."
printf '%s' "$block_reason" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
exit 0

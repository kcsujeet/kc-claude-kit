#!/usr/bin/env bash
# PreToolUse guard for Edit, Write and MultiEdit (kc-process:look-back §LB10): on a lesson branch,
# a check file (a script, hook, test, eval, CI workflow or lint rule) is written only after the
# person has seen the lessons and agreed. The branch's ledger.tsv must hold a line
# `approved<TAB><the person's words>`, and those words must be in a message the person typed or an
# answer they gave in this session (feedback-ledger.sh list over the hook's transcript_path), so an
# agent cannot build first and write the approval itself.
#
# Armed on a branch, not the default one, whose name starts with "lesson" (lesson-x, lessons/x) or
# that has a ledger folder: $KC_LEDGER_DIR, or <git dir>/kc-ledger/<branch, with / as ->. Files
# inside the ledger folder and files that are not check files are never blocked. Without jq it
# allows. Output: the PreToolUse deny JSON on a blocked write, nothing otherwise. Always exits 0.
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-reviewer)/scripts/lib/risk-paths.sh" 2>/dev/null || exit 0

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
file_path=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null)
[ -n "$file_path" ] || exit 0

# The nearest existing folder of the file: a new file's folder may not exist yet.
probe_dir=$(dirname "$file_path")
while [ ! -d "$probe_dir" ] && [ "$probe_dir" != / ]; do probe_dir=$(dirname "$probe_dir"); done
repo_dir=$(git -C "$probe_dir" rev-parse --show-toplevel 2>/dev/null) || exit 0
branch=$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD 2>/dev/null) || exit 0
case "$branch" in main | master | develop | trunk | HEAD) exit 0 ;; esac
ledger_dir=${KC_LEDGER_DIR:-$(git -C "$repo_dir" rev-parse --absolute-git-dir)/kc-ledger/${branch//\//-}}
case "$branch" in
  lesson*) ;;
  *) [ -d "$ledger_dir" ] || exit 0 ;;
esac

repo_real=$(cd "$repo_dir" && pwd -P)
file_real="$(cd "$probe_dir" && pwd -P)${file_path#"$probe_dir"}"
relative_path=${file_real#"$repo_real"/}
if [ -d "$ledger_dir" ]; then
  case "$file_real" in "$(cd "$ledger_dir" && pwd -P)"/*) exit 0 ;; esac
fi
printf '%s\n' "$relative_path" | grep -Eq "$KC_CHECK_PATHS" || exit 0

deny() {
  local reason
  reason=$(printf '%s' "$1" | sed 's/["\\]//g')
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked by the kc-process plugin (kc-process:look-back §LB10): %s"}}\n' "$reason"
  exit 0
}

approval_words=""
[ ! -f "$ledger_dir/ledger.tsv" ] || approval_words=$(awk -F'\t' '$1 == "approved" { print $2; exit }' "$ledger_dir/ledger.tsv")
[ -n "$approval_words" ] || deny "this lesson branch builds a check ($relative_path) before the person agreed to the lessons. Show them every lesson with the check that will hold it, then add their reply to $ledger_dir/ledger.tsv as one line: approved<TAB><their words, quoted exactly>."
if [ -n "$transcript" ] && [ -r "$transcript" ]; then
  bash "$scripts_dir/feedback-ledger.sh" list "$transcript" 2>/dev/null \
    | awk -F'\t' '$2 == "typed" || $2 == "answer"' | grep -qiF -- "$approval_words" \
    || deny "the approved line in $ledger_dir/ledger.tsv quotes words the person did not type in this session. Show them the lessons and quote their reply exactly; never write it yourself."
fi
exit 0

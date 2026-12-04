#!/usr/bin/env bash
# PreToolUse guard for Edit, Write and MultiEdit (kc-process:look-back §LB10): on a lesson branch,
# a check file (a script, hook, test, eval, CI workflow or lint rule) is written only after the
# person has seen the lessons and agreed. The branch's ledger.tsv must hold one line
# `approved<TAB><the person's words>`, judged by `feedback-ledger.sh approval` over the hook's
# transcript_path: the words are the person's reply in this session, so an agent cannot build first
# and write the approval itself.
#
# Armed on a branch, not the default one, whose name starts with "lesson" (lesson-x, lessons/x) or
# that has a ledger folder: $KC_LEDGER_DIR, or <git dir>/kc-ledger/<branch, with / as ->. Files
# inside the ledger folder and files that are not check files are never blocked. Without jq it
# allows. Output: the PreToolUse deny JSON on a blocked write, nothing otherwise. Always exits 0.
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"
# shellcheck source=lib/repo-paths.sh
. "$scripts_dir/lib/repo-paths.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-reviewer)/scripts/lib/risk-paths.sh" 2>/dev/null || exit 0

command -v jq >/dev/null 2>&1 || exit 0
input=$(cat)
file_path=$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
transcript=$(printf '%s' "$input" | jq -r '.transcript_path // empty' 2>/dev/null)
[ -n "$file_path" ] || exit 0

probe_dir=$(get_existing_folder "$file_path")
repo_dir=$(git -C "$probe_dir" rev-parse --show-toplevel 2>/dev/null) || exit 0
branch=$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD 2>/dev/null) || exit 0
case "$branch" in main | master | develop | trunk | HEAD) exit 0 ;; esac
ledger_dir=$(get_ledger_dir "$repo_dir" "$branch")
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

# Without the transcript no approval can be checked, so none is taken.
if [ -z "$transcript" ] || [ ! -r "$transcript" ]; then
  approval_problem="the session transcript (${transcript:-none given}) cannot be read, so no approval can be checked"
elif [ -f "$ledger_dir/ledger.tsv" ]; then
  approval_problem=$(bash "$scripts_dir/feedback-ledger.sh" approval "$ledger_dir/ledger.tsv" "$transcript" 2>&1) && exit 0
else
  approval_problem="approved: no ledger.tsv yet"
fi
print_pretooluse_deny "Blocked by the kc-process plugin (kc-process:look-back §LB10): this lesson branch builds a check ($relative_path) before the person agreed to the lessons. Show them every lesson with the check that will hold it, then add their reply to $ledger_dir/ledger.tsv as one line: approved<TAB><their words, quoted exactly>; never write it yourself. Now: $approval_problem"
exit 0

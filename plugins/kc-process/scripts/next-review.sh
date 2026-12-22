#!/usr/bin/env bash
# Says whether content changed since the last review needs another one (kc-process:self-correct). A change gets one
# review; later edits are listed in fixes.txt and their tests run, with two exceptions, decided here:
#   bugs  the edits since the last review add a risk (pass-size.sh's risk: lines): one bug reviewer, on that change.
#         A file edited only to fix a finding a round of the pass reported (fixes.txt) is left out, so a fix
#         never asks for the review that would ask for the next.
#   full  they add more than $MAX_ADDED_LINES lines since the last full review (tests, documents, locale and generated
#         files not counted), or the change has no full review yet: one review as usual, on that change.
# A merge of the base branch is not an edit of the change.
#
# Usage: next-review.sh [--pass <dir>] [--tree <hash>]
#   --pass  The pass folder; its closed rounds say what was reviewed. Without them, the branch's last record does.
#   --tree  The content (default: the working tree as it is now).
# Prints REVIEW=none|bugs|full, a why: line, and since: <tree> when only the change since then is reviewed
# (gather-review.sh --worktree <base> --since-tree <tree>). Exits 0, or 2 on a usage error.
set -euo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"
# shellcheck source=lib/reviewed-content.sh
. "$scripts_dir/lib/reviewed-content.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer || echo /nonexistent)/scripts
# shellcheck source=/dev/null
. "$reviewer_scripts/lib/risk-paths.sh"
# shellcheck source=/dev/null
. "$reviewer_scripts/lib/findings.sh"
readonly MAX_ADDED_LINES=200
readonly DOCUMENT_PATHS='\.(md|mdx|rst)$' # reworded text is no rebuild

usage() { echo "usage: next-review.sh [--pass <dir>] [--tree <hash>]" >&2; exit 2; }
pass_dir="" tree=""
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] || usage
  case "$1" in
    --pass) pass_dir=$2 ;;
    --tree) tree=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[ -n "$tree" ] || tree=$(bash "$reviewer_scripts/tree-hash.sh")

# answer <none|bugs|full> <why> [<since tree>]
answer() {
  printf 'REVIEW=%s\nwhy: %s\n' "$1" "$2"
  [ -z "${3:-}" ] || echo "since: $3"
  exit 0
}

set_reviewed_content "$pass_dir"
[ -n "$reviewed_full" ] || answer full "this change has no review yet"
read -r full_tree full_base full_head <<< "$reviewed_full"
read -r last_tree last_base last_head <<< "$reviewed_last"
if ! git cat-file -e "$full_tree^{tree}" 2>/dev/null || ! git cat-file -e "$last_tree^{tree}" 2>/dev/null; then
  answer full "the reviewed content is not in this repository, so what changed since cannot be read"
fi

added=$({ list_own_changed_files "$full_tree" "$tree" "$full_base" "$full_head" | grep -vE "$KC_RISK_UNCOUNTED_PATHS|$DOCUMENT_PATHS" || true; } \
  | count_own_added_lines "$full_tree" "$tree" "$full_base" "$full_head")
[ "$added" -le "$MAX_ADDED_LINES" ] || answer full "$added lines added since the last full review, over $MAX_ADDED_LINES" "$full_tree"

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
list_own_changed_files "$last_tree" "$tree" "$last_base" "$last_head" > "$work_dir/changed-files.txt"
[ -s "$work_dir/changed-files.txt" ] || answer none "the change holds what was reviewed"
if [ -n "$pass_dir" ]; then
  list_fix_only_files "$pass_dir" > "$work_dir/fix-only.txt"
  { grep -vxF -f "$work_dir/fix-only.txt" "$work_dir/changed-files.txt" || true; } > "$work_dir/counted.txt"
  mv "$work_dir/counted.txt" "$work_dir/changed-files.txt"
  [ -s "$work_dir/changed-files.txt" ] || answer none "only reported findings were fixed: list the edits in fixes.txt and run their tests"
fi
changed=()
while IFS= read -r path; do changed+=(":(top,literal)$path"); done < "$work_dir/changed-files.txt"
git diff --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$last_tree" "$tree" -- "${changed[@]}" > "$work_dir/review.diff"
risks=$(list_risk_kinds "$work_dir/review.diff" "$work_dir/changed-files.txt" | paste -sd ';' -)
case "$risks" in *'pass-size.sh failed'*) answer full "pass-size.sh failed, so the risk of the edits cannot be read" "$last_tree" ;; esac
[ -z "$risks" ] || answer bugs "the edits since the last review add a risk: $risks" "$last_tree"
answer none "$added lines added since the last full review and no new risk: list the edits in fixes.txt and run their tests"

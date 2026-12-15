#!/usr/bin/env bash
# Prints the files that differ between two trees of the repo in the current folder, one per line: the content
# check behind the edit guards (a guard reads a command's text, never what a script it starts writes, so a
# changed tree is the proof). Trees come from tree-hash.sh (the working tree now) or `git rev-parse <rev>^{tree}`.
#
# Usage: tree-changes.sh <tree-a> <tree-b>
#
# Files the kit's own commit step rewrites are left out: a plugin's version in .claude-plugin/plugin.json and the
# marketplace.json that lists it. Exits 0 (nothing printed when the trees match), 2 on a usage error or a tree
# git does not know.
set -euo pipefail

readonly COMMIT_STEP_FILES='(^|/)\.claude-plugin/(plugin|marketplace)\.json$'

[ "$#" -eq 2 ] || { echo "usage: $(basename "$0") <tree-a> <tree-b>" >&2; exit 2; }
git diff-tree -r --name-only --no-renames "$1" "$2" 2>/dev/null | grep -Ev "$COMMIT_STEP_FILES" || true
if ! git cat-file -e "$1^{tree}" 2>/dev/null || ! git cat-file -e "$2^{tree}" 2>/dev/null; then
  echo "$(basename "$0"): not a tree: $1 or $2" >&2
  exit 2
fi

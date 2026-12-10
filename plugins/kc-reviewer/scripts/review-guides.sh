#!/usr/bin/env bash
# Lists the repo's own review guidance files that apply to a diff, so the project-conventions topic
# grades the diff against every one of them, not only a file at one fixed path.
#
# Usage: review-guides.sh <changed-files> [<repo-root>] [<source-tree>]
#
#   <changed-files>  One repo-relative path per line (gather-review.sh's changed-files.txt).
#   <repo-root>      The target repo (default: the current directory).
#   <source-tree>    Read the files at this commit or tree (git ls-tree) instead of the working tree.
#
# A guidance file is `.claude/review-conventions.md` at the repo root, or a file named `review.md` or
# `review-<anything>.md`, matched case-insensitively (`REVIEW.md`, `Review-api.md`), that sits in the
# repo root or in a folder holding a changed file or above one. Like CLAUDE.md, a nested file adds to
# the ones above it for the files under it; a guide in a folder the diff does not touch is not listed.
#
# Prints one repo-relative path per line: `.claude/review-conventions.md` first, then each folder's
# guides by name, a folder before the folders under it. A folder the diff deleted has none.
# Prints nothing when the repo has none. Exits 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -ge 1 ] && [ "$#" -le 3 ] || { echo "usage: $script_name <changed-files> [<repo-root>] [<source-tree>]" >&2; exit 2; }
changed_files=$1
repo_root=${2:-.}
source_tree=${3:-}
[ -f "$changed_files" ] || { echo "$script_name: no such file list: $changed_files" >&2; exit 2; }
[ -d "$repo_root" ] || { echo "$script_name: no such repo root: $repo_root" >&2; exit 2; }

# Every folder a changed file sits in or under, as a repo-relative path ("" is the root).
# Sorted, a folder comes before the folders under it.
folders=$(awk '{ path = $0; while (sub(/\/[^\/]*$/, "", path)) print path; print "" }' "$changed_files" | LC_ALL=C sort -u)

# Prints the names of the files directly in <folder>.
list_folder_files() {
  local prefix=${1:+$1/}
  if [ -n "$source_tree" ]; then
    git -C "$repo_root" ls-tree --name-only "$source_tree:$prefix" 2>/dev/null || true
  else
    { find "$repo_root/$prefix" -mindepth 1 -maxdepth 1 -type f 2>/dev/null || true; } | sed 's#^.*/##' | LC_ALL=C sort
  fi
}

has_conventions_file() {
  if [ -n "$source_tree" ]; then
    git -C "$repo_root" cat-file -e "$source_tree:.claude/review-conventions.md" 2>/dev/null
  else
    [ -f "$repo_root/.claude/review-conventions.md" ]
  fi
}

if has_conventions_file; then echo ".claude/review-conventions.md"; fi
while IFS= read -r folder; do
  list_folder_files "$folder" | awk -v prefix="${folder:+$folder/}" 'tolower($0) ~ /^review(-[^\/]*)?\.md$/ { print prefix $0 }'
done <<< "$folders"

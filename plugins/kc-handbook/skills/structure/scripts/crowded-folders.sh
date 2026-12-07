#!/usr/bin/env bash
# structure §S23: a folder the diff adds several files to that is already crowded, so the new unit's
# pieces (its component, hook, helpers, tests) land loose beside unrelated files instead of in a
# folder named after the unit. Each hit is a verdict: group the new files, or why they stay flat.
#
# Usage: crowded-folders.sh <diff-file|-> [repo-root]
# For each folder the diff adds 3 or more code files to, counts the files directly in it after the
# change (from repo-root, default the current directory). A folder with more than 12 files is a hit,
# reported on the first file the diff adds there.
# Prints `path:1: <folder> holds N files after the diff, M of them new` per hit.
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
readonly MIN_NEW_FILES=3
readonly MAX_FILES=12

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
{ kc_added_files "$work_dir/review.diff" | grep -E "$KC_CODE_PATHS" || true; } > "$work_dir/added.txt"

awk '{ folder = $0; if (sub(/\/[^\/]*$/, "", folder) == 0) folder = "."; print folder "\t" $0 }' "$work_dir/added.txt" |
  sort -t "$(printf '\t')" -k1,1 -s |
  awk -F '\t' '
    $1 != folder { if (folder != "") print folder "\t" count "\t" first; folder = $1; count = 0; first = $2 }
    { count++ }
    END { if (folder != "") print folder "\t" count "\t" first }
  ' |
  while IFS=$'\t' read -r folder new_count first_file; do
    [ "$new_count" -ge "$MIN_NEW_FILES" ] || continue
    [ -d "$repo_root/$folder" ] || continue
    file_count=$(find "$repo_root/$folder" -mindepth 1 -maxdepth 1 -type f | grep -c . || true)
    [ "$file_count" -gt "$MAX_FILES" ] || continue
    printf '%s:1: %s holds %d files after the diff, %d of them new; group the new unit in a folder named after it\n' \
      "$first_file" "$folder" "$file_count" "$new_count"
  done

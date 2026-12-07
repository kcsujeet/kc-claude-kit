#!/usr/bin/env bash
# react §R41: one self-closing JSX element, props and all, written twice in one file, where the diff
# adds at least one of the two (a status chip in both branches of a condition, an icon copied into two
# list rows, a form field copied into a second section). A wrapper around children (`<Stack spacing>`)
# is layout, not a copy. One copy behind a condition, a variable or a small
# component says it once; two copies drift when one is edited.
#
# Usage: repeated-jsx.sh <diff-file|-> [repo-root]
# For each .tsx/.jsx file outside tests the diff adds lines to, reads the file whole from repo-root
# (default: the current directory) and lists each self-closing element (spread over lines or not,
# whitespace aside) that has a prop and appears again in the file, when the diff adds that line.
# Prints `path:line: text [same element at line N]` per hit, the tag's first line.
# Built for recall: each hit gets a verdict (say it once, or why the two must stay apart).
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" |
  KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ /\.(tsx|jsx)$/ && $1 !~ ENVIRON["KC_TEST"] { print $1 "\t" $2 }' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0

cut -f1 "$work_dir/added.tsv" | sort -u > "$work_dir/paths.txt"
while IFS= read -r path; do
  [ -f "$repo_root/$path" ] || continue
  added_lines=$(awk -F '\t' -v path="$path" '$1 == path { printf "%s,", $2 }' "$work_dir/added.tsv")
  awk -v path="$path" -v added_lines="$added_lines" '
    function squeeze(s) {
      gsub(/[ \t]+/, " ", s)
      sub(/^ /, "", s)
      sub(/ $/, "", s)
      return s
    }
    # An element with no prop (`<Divider />`) or with children (`<Stack spacing={2}>`) is layout, not
    # a copy worth one name.
    function is_leaf_with_props(tag) { return tag ~ /=/ && tag ~ /\/>$/ }
    function remember(tag, start_line, first_text) {
      tag = squeeze(tag)
      if (!is_leaf_with_props(tag)) return
      count++
      tags[count] = tag
      starts[count] = start_line
      texts[count] = first_text
    }
    BEGIN {
      split(added_lines, added_list, ",")
      for (i in added_list) if (added_list[i] != "") is_added[added_list[i]] = 1
    }
    open_tag != "" {
      open_tag = open_tag " " $0
      if ($0 ~ />/) {
        sub(/>.*$/, ">", open_tag)
        remember(open_tag, open_start, open_text)
        open_tag = ""
      }
      next
    }
    match($0, /<[A-Z][A-Za-z0-9.]*/) {
      rest = substr($0, RSTART)
      if (rest ~ />/) {
        sub(/>.*$/, ">", rest)
        remember(rest, FNR, $0)
      } else {
        open_tag = rest
        open_start = FNR
        open_text = $0
      }
    }
    END {
      for (i = 1; i <= count; i++) {
        if (!(starts[i] in is_added)) continue
        for (j = 1; j <= count; j++) {
          if (j == i || tags[j] != tags[i]) continue
          printf "%s:%s: %s [same element at line %s]\n", path, starts[i], texts[i], starts[j]
          break
        }
      }
    }
  ' "$repo_root/$path"
done < "$work_dir/paths.txt"

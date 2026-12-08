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
    function record_leaf_element(tag, start_line, first_text) {
      tag = squeeze(tag)
      if (!is_leaf_with_props(tag)) return
      count++
      tags[count] = tag
      starts[count] = start_line
      texts[count] = first_text
    }
    # Opens the next tag at or after `from` on this line; returns where it starts, or 0 when none does.
    function open_next_tag(from) {
      if (!match(substr($0, from), /<[A-Z][A-Za-z0-9.]*/)) return 0
      in_tag = 1
      brace_depth = 0
      quote = ""
      tag_text = ""
      tag_start = FNR
      tag_first_text = $0
      return from + RSTART - 1
    }
    # Reads one character of an open tag: braces and quotes nest, and `>` outside both closes the tag.
    function read_tag_character(character) {
      tag_text = tag_text character
      if (quote != "") { if (character == quote) quote = ""; return }
      if (character == "{") { brace_depth++; return }
      if (character == "}") { brace_depth--; return }
      if (brace_depth > 0) return
      if (character == "\"" || character == "\047") { quote = character; return }
      if (character != ">") return
      record_leaf_element(tag_text, tag_start, tag_first_text)
      in_tag = 0
    }
    # The first other element written exactly like element `i`, or 0 when it is the only one.
    function get_first_copy_index(i,    j) {
      for (j = 1; j <= count; j++) if (j != i && tags[j] == tags[i]) return j
      return 0
    }
    BEGIN {
      split(added_lines, added_list, ",")
      for (i in added_list) if (added_list[i] != "") is_added[added_list[i]] = 1
    }
    # Walk each line a character at a time: a tag ends at the first `>` outside braces and quotes, so
    # a prop holding `=>` or `a > b` stays inside it, a tag may span lines, and a line may hold several.
    {
      position = 1
      line_length = length($0)
      while (position <= line_length) {
        if (!in_tag) position = open_next_tag(position)
        if (position == 0) break
        read_tag_character(substr($0, position, 1))
        position++
      }
      if (in_tag) tag_text = tag_text " "
    }
    END {
      for (i = 1; i <= count; i++) {
        if (!(starts[i] in is_added)) continue
        copy_index = get_first_copy_index(i)
        # Two copies on one line would print the same hit twice.
        hit = starts[i] SUBSEP starts[copy_index]
        if (copy_index == 0 || hit in printed) continue
        printed[hit] = 1
        printf "%s:%s: %s [same element at line %s]\n", path, starts[i], texts[i], starts[copy_index]
      }
    }
  ' "$repo_root/$path"
done < "$work_dir/paths.txt"

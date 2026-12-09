#!/usr/bin/env bash
# react §R43: a tooltip whose child cannot take keyboard focus (plain text, a span, div, paragraph,
# Typography or Box with no focusable element and no tabIndex inside). The tooltip never opens for
# keyboard or screen-reader users, so what it says is lost to them. The child is wrapped in, or becomes,
# a focusable element (a button, link or an element with tabIndex).
#
# Usage: tooltip-focus.sh <diff-file|-> [repo-root]
# For each .tsx/.jsx file outside tests the diff changes, reads it whole from repo-root (default: the
# current directory). A `<Tooltip ...>` block is checked when any line of it is an added line. The
# opening tag is skipped by tracking braces, so a `title={<Button/>}` prop does not count as a child.
# Prints `path:line: text [tooltip child is not focusable]` per block, the line being the opening tag's.
# A child that is another component (`<UserBadge />`) or an expression (`{children}`) is not judged:
# it may be focusable. Built for recall: each hit gets a verdict (wrap the child, or why it is focusable).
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

cut -f1 "$work_dir/added.tsv" | sort -u | while IFS= read -r path; do
  [ -f "$repo_root/$path" ] || continue
  awk -F '\t' -v path="$path" '$1 == path { print $2 }' "$work_dir/added.tsv" > "$work_dir/lines.txt"
  awk -v path="$path" -v lines="$work_dir/lines.txt" '
    BEGIN { while ((getline l < lines) > 0) added[l] = 1 }
    # Closes the block: judge its body.
    function judge(   first, tag) {
      body = body_text
      if (!block_added) return
      if (body ~ /<(button|a|input|select|textarea|summary)[ \t\/>]/) return
      if (body ~ /<[A-Za-z.]*(Button|Link|Chip|Input|Select|Checkbox|Switch|Radio|Fab|Tab|Autocomplete|TextField|Anchor|MenuItem)[ \t\/>]/) return
      if (body ~ /tabIndex[ \t]*=/ || body ~ /role[ \t]*=[ \t]*["{]*button/) return
      first = body; sub(/^[ \t\n]+/, "", first)
      if (first == "") return
      if (substr(first, 1, 1) == "{") return
      if (substr(first, 1, 1) == "<") {
        tag = first; sub(/^</, "", tag); sub(/[^A-Za-z0-9.].*$/, "", tag)
        if (tag !~ /^(span|div|p|Typography|Box|Stack|Text)$/) return
      }
      printf "%s:%d: %s [tooltip child is not focusable]\n", path, start_line, start_text
    }
    {
      if (!in_block && $0 ~ /<Tooltip([ \t>]|$)/ ) {
        in_block = 1; in_open = 1; depth = 0; body_text = ""; block_added = 0; start_line = FNR; start_text = $0
        rest = $0; sub(/^.*<Tooltip/, "", rest)
      } else if (in_block) { rest = $0 } else { next }
      if (FNR in added) block_added = 1
      n = length(rest)
      for (i = 1; i <= n && in_block; i++) {
        c = substr(rest, i, 1)
        if (in_open) {
          if (c == "{") depth++
          else if (c == "}") depth--
          else if (c == ">" && depth == 0) { in_open = 0; rest = substr(rest, i + 1); n = length(rest); i = 0 }
          continue
        }
        if (substr(rest, i, 10) == "</Tooltip>") { body_text = body_text substr(rest, 1, i - 1); judge(); in_block = 0; break }
      }
      if (in_block && !in_open) {
        end = index(rest, "</Tooltip>")
        body_text = body_text (end ? substr(rest, 1, end - 1) : rest) "\n"
      }
    }
  ' "$repo_root/$path"
done

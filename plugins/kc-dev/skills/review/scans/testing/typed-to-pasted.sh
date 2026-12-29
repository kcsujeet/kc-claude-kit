#!/usr/bin/env bash
# Text a test used to type and now pastes or sets in one go. That is faster, and right for most fields, but a form that
# reacts to each key (a search, a mask, a value copied along while typing) is then no longer tested. Each hit is a
# verdict: say that nothing reacts per key, or type that one.
#
# Usage: typed-to-pasted.sh <diff-file|->
# Prints `path:line: text` for every pasted or set text the diff adds to a test file (`KC_TEST_PATHS` in
# lib/diff-lines.sh) that loses more typing calls than it gains, or to a new one when the whole diff does.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

readonly TYPES='\.(type|keyboard|pressSequentially|typeText|send_keys)\('
readonly SETS='\.(paste|fill|setValue|set)\(|fireEvent\.(change|input|paste)\('

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_changed_lines "$work_dir/review.diff" | KC_TYPES=$TYPES KC_PATHS=$KC_TEST_PATHS awk -F '\t' '
  { text = $0; sub(/^[^\t]*\t[^\t]*\t/, "", text) }
  $1 ~ ENVIRON["KC_PATHS"] && text ~ ENVIRON["KC_TYPES"] { lost[$1] += ($2 == "-") ? 1 : -1 }
  END { for (path in lost) { total += lost[path]; if (lost[path] > 0) print path } if (total > 0) print "new files" }
' > "$work_dir/lost.txt"
# Tests moved to a new file take their typing with them, so a new file is judged by the whole change.
if grep -qx 'new files' "$work_dir/lost.txt"; then kc_added_files "$work_dir/review.diff" >> "$work_dir/lost.txt"; fi
kc_scan "$work_dir/review.diff" "$SETS" "" "$KC_TEST_PATHS" |
  LOST="$work_dir/lost.txt" awk -F: 'BEGIN { while ((getline path < ENVIRON["LOST"]) > 0) lost[path] = 1 } $1 in lost'

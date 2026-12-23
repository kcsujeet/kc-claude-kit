#!/usr/bin/env bash
# Test files (`KC_TEST_PATHS` in lib/diff-lines.sh) that lose more checks than they gain, a deleted file included.
# Each one has to say where the lost checks went: merged, moved, or dropped because nothing can break them.
#
# Usage: dropped-checks.sh <diff-file|->
# Prints `path: <n> checks removed, <n> added` per file, and a last line with the totals when any file is listed.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

kc_changed_lines "$1" | KC_PATHS=$KC_TEST_PATHS awk -F '\t' '
  $1 !~ ENVIRON["KC_PATHS"] { next }
  {
    text = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", text)
    if (text !~ /(^|[^A-Za-z0-9_])(expect|assert[A-Za-z_]*|is_expected|refute[a-z_]*)([ (.]|$)/) next
    if (!($1 in is_seen)) { is_seen[$1] = 1; paths[++path_count] = $1 }
    count[$1, $2]++
    total[$2]++
  }
  END {
    for (i = 1; i <= path_count; i++) {
      path = paths[i]
      if (count[path, "-"] <= count[path, "+"]) continue
      print path ": " count[path, "-"] " checks removed, " count[path, "+"] + 0 " added"
      is_listed = 1
    }
    if (is_listed) print "all test files: " total["-"] " checks removed, " total["+"] + 0 " added"
  }
'

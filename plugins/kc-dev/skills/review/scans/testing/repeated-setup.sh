#!/usr/bin/env bash
# Tests of one file that start with the very same setup call (`renderCard()`, `await page.goto('/cart')`), so the same
# screen is built again to check one more thing. They can be one test with several checks. A call with other arguments
# is another starting state, and stays its own test. An inline `render(<Card` belongs to repeated-render.sh.
#
# Usage: repeated-setup.sh <diff-file|->
# Scans only the lines the diff adds in test files (`KC_TEST_PATHS` in lib/diff-lines.sh) and prints
# `path:line: text` for every setup call that opens 2+ of the tests added to a file.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

kc_added_lines "$1" | KC_PATHS=$KC_TEST_PATHS awk -F '\t' '
  $1 !~ ENVIRON["KC_PATHS"] { next }
  {
    text = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", text)
    if ($1 != path) is_test_open = 0
    path = $1
    if (text ~ /^[ \t]*(it|test)[.(]/ || text ~ /^[ \t]*(it|scenario|specify) .*do[ \t]*$/) {
      is_test_open = text !~ /test\.(describe|before|after)/
      next
    }
    if (!is_test_open || text ~ /^[ \t]*$/) next
    is_test_open = 0
    if (text !~ /(^|[^A-Za-z0-9_])(render|mount|visit|goto)[A-Za-z]*[ (]/) next
    if (text ~ /render\([ ]*</) next
    call = text
    gsub(/^[ \t]+|[ \t]+$/, "", call)
    key = $1 SUBSEP call
    seen[key]++
    count++
    hit_key[count] = key
    hit_line[count] = $1 ":" $2 ": " text
  }
  END { for (i = 1; i <= count; i++) if (seen[hit_key[i]] >= 2) print hit_line[i] }
'

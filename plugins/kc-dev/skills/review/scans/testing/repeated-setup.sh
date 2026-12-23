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
  function count_of(text, brackets) { return gsub(brackets, "", text) }
  $1 !~ ENVIRON["KC_PATHS"] { next }
  {
    text = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", text)
    # Unchanged lines in between belong to a test this scan cannot see the start of.
    if ($1 != path || $2 != line + 1) { is_test_open = 0; call = "" }
    path = $1
    line = $2
    if (text ~ /^[ \t]*(it|test)[.(]/ || text ~ /^[ \t]*(it|scenario|specify) .*do[ \t]*$/) {
      is_test_open = text !~ /test\.(describe|before|after)/
      call = ""
      next
    }
    if (!is_test_open || text ~ /^[ \t]*$/) next
    if (call == "") {
      if (text !~ /(^|[^A-Za-z0-9_])(render|mount|visit|goto)[A-Za-z]*[ (]/) { is_test_open = 0; next }
      first_line = $1 ":" $2 ": " text
    }
    # A call can run over several lines, and its arguments are what tells two starting states apart.
    gsub(/^[ \t]+|[ \t]+$/, "", text)
    call = call text
    if (count_of(call, "[(\\[{]") > count_of(call, "[])}]")) next
    is_test_open = 0
    if (call !~ /render\([ ]*</) {
      seen[$1 SUBSEP call]++
      count++
      hit_key[count] = $1 SUBSEP call
      hit_line[count] = first_line
    }
    call = ""
  }
  END { for (i = 1; i <= count; i++) if (seen[hit_key[i]] >= 2) print hit_line[i] }
'

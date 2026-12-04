#!/usr/bin/env bash
# simplicity §P1: the same line written out again and again across the diff, code, tests and comments
# alike: a store reset or request filter pasted into every test case, a mock re-declared in several
# test files, the same explanation commented on six hooks. Each is knowledge with more than one
# source; a hit is consolidated (a helper, a shared mock, one comment on the unit that owns the
# reason) or kept with a reason.
#
# Usage: repeated-lines.sh <diff-file|->
# A line is compared trimmed, and must hold 25 or more characters and a letter, and be a comment or a
# statement ending in a call. Import lines, lone brackets, object properties, assertions (expect,
# assert), test steps (awaited actions, renders), hook calls and test case or group openers are left
# out: they repeat by nature. A line added 3 or more times anywhere in the diff is a hit, and so is one added twice
# across or within test files (KC_TEST_PATHS), where setup is copied most.
# Prints `path:line: text (added N times)` for every copy of each repeated line.
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"
# A shorter line is too generic to be one piece of knowledge; MIN_COPIES copies anywhere, or
# MIN_TEST_COPIES in test files, where setup is copied most, make a hit.
readonly MIN_LINE_LENGTH=25
readonly MIN_COPIES=3
readonly MIN_TEST_COPIES=2

kc_added_lines "$1" | KC_CODE=$KC_CODE_PATHS KC_TEST=$KC_TEST_PATHS awk -F '\t' \
  -v min_line_length="$MIN_LINE_LENGTH" -v min_copies="$MIN_COPIES" -v min_test_copies="$MIN_TEST_COPIES" '
  $1 !~ ENVIRON["KC_CODE"] { next }
  {
    text = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", text)
    key = text
    gsub(/^[ \t]+|[ \t]+$/, "", key)
    if (length(key) < min_line_length || key !~ /[A-Za-z]/) next
    if (key ~ /^(import |from |export \{|export \*|require\(|\}|\)|\]|<\/)/) next
    if (key ~ /^(await )?(expect|assert)[A-Za-z]*[(.]/) next
    if (key ~ /^(it|test|describe|context|scenario|feature)(\.[a-z]+)?\(/) next
    # A test step (an awaited action, a render) and a hook call are the case itself, not setup.
    if (key ~ /^(await |(const|let) [^=]+= await |render[A-Za-z]*\(|(const|let) [^=]+= use[A-Z])/) next
    # Statements and comments only: a property line of an object literal repeats by nature.
    is_comment = (key ~ /^(\/\/|\/\*|\*|#)/)
    is_statement = (key ~ /\)[;]?$/)
    if (!is_comment && !is_statement) next
    n++
    hit_key[n] = key; hit_out[n] = $1 ":" $2 ": " key
    count[key]++
    if ($1 ~ ENVIRON["KC_TEST"]) test_count[key]++
  }
  END {
    for (i = 1; i <= n; i++) {
      k = hit_key[i]
      if (count[k] >= min_copies || test_count[k] >= min_test_copies) print hit_out[i] " (added " count[k] " times)"
    }
  }
'

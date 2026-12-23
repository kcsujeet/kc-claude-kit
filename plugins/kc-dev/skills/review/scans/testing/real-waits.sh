#!/usr/bin/env bash
# Added lines in test files (`KC_TEST_PATHS` in lib/diff-lines.sh) that wait out real time: a sleep, a timer with a
# delay, or a page that waits a fixed number of milliseconds. A timer with no delay or a delay of 0 is one tick and is
# not matched; a line that moves a fake timer forward is not either.
#
# Usage: real-waits.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

word_start='(^|[^A-Za-z0-9_$])'
include_pattern="(${word_start}setTimeout\\(.*, *[1-9][0-9_]*\\)[;)}, ]*(//.*)?\$|${word_start}sleep[ (]+[0-9.]*[1-9]|waitForTimeout\\( *[1-9]|cy\\.wait\\( *[1-9])"
kc_scan "$1" "$include_pattern" "" "$KC_TEST_PATHS"

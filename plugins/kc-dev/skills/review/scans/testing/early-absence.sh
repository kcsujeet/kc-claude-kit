#!/usr/bin/env bash
# Added lines in test files (`KC_TEST_PATHS` in lib/diff-lines.sh) that check something is gone, hidden or never
# called, right after an awaited step and with nothing in between that shows the page has updated. The check can
# then pass on the old page. A wait (`waitFor`, `findBy...`) or a check that something is there clears it. A click or a
# key press is left alone, since the testing library lets the page settle after one.
#
# Usage: early-absence.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

kc_shown_lines "$1" | KC_PATHS=$KC_TEST_PATHS awk -F '\t' '
  $1 !~ ENVIRON["KC_PATHS"] { next }
  {
    text = $0
    sub(/^[^\t]*\t[^\t]*\t[^\t]*\t/, "", text)
    # Unchanged lines are read as well: one can hold the wait, or only close the call. Lines the diff leaves out
    # may hold the wait, so only lines that follow each other are judged together.
    if ($1 != path || $2 != line + 1 || text ~ /^[ \t]*(it|test|describe|beforeEach|afterEach)[.(]/) is_unsettled = 0
    path = $1
    line = $2
    if (text ~ /(waitFor|findBy|findAllBy)/) { is_unsettled = 0; next }
    is_absence = text ~ /expect\(.*(\.not\.(toBeInTheDocument|toBeVisible|toHaveBeenCalled)|query(All)?By.*\.(toBeNull|toHaveLength\(0\))|toBeEmptyDOMElement)/
    if (text ~ /\.not\.(toBeNull|toHaveLength\(0\)|toBeEmptyDOMElement)/) is_absence = 0
    if (is_absence) {
      if (is_unsettled && $3 == "+" && text !~ /await expect/) print $1 ":" $2 ": " text
      next
    }
    if (text ~ /expect\(/) is_unsettled = 0
    else if (text ~ /^[ \t]*await / && text !~ /await (user|userEvent|fireEvent)\./) is_unsettled = 1
  }
'

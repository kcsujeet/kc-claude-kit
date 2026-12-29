#!/usr/bin/env bash
# Added lines in test files (`KC_TEST_PATHS` in lib/diff-lines.sh)
# holding a bound or truthiness matcher, or a number matched by a pattern with no `^` (`/33.180/` also matches
# "$133,180"), where an exact value may be known.
# `toBeCloseTo` is the stated-tolerance form and is not matched.
#
# Usage: loose-assertions.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

include_pattern='(toBeGreaterThan|toBeLessThan|toBeGreaterThanOrEqual|toBeLessThanOrEqual|toBeTruthy|toBeFalsy|toBeDefined|not\.toBeNull|not\.toBeUndefined)'
open_number_pattern='(ByText|toMatch|toHaveTextContent|toContainText|toHaveText)\([[:space:]]*/([^/^]*[^/^{,\\])?[0-9]'
kc_scan "$1" "$include_pattern|$open_number_pattern" "" "$KC_TEST_PATHS"

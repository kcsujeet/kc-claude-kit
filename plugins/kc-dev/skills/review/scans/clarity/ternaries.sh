#!/usr/bin/env bash
# Added lines holding a ternary `?` in one line. A `?` that is part of `?.`,
# `??`, or an optional `?:` is skipped; a line holding both an optional property
# and a real ternary is still a hit. A `?` at a line's start or end is a ternary over
# several lines, which multi-line-ternaries.sh lists. A `?` inside a string or regex
# over-matches and is dismissed by hand.
#
# Usage: ternaries.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

include_pattern='(^|[^?])[?]([^.?:]|$)'
over_lines_pattern='^[[:space:]]*[?]([^.?]|$)|[[:space:]][?][[:space:]]*$'
kc_scan "$1" "$include_pattern" "$over_lines_pattern"

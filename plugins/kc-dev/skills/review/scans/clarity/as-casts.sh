#!/usr/bin/env bash
# Added lines holding a type assertion, including
# `as string`, `as const`, `as unknown as T` and casts to an object or tuple
# type (`as { url: string }`, `as [number, number]`). Comment lines and one-line
# import and export aliases (`import { x as y }`) are left out; the word "as" in
# a string still matches and is dismissed by hand.
#
# Usage: as-casts.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

include_pattern='(^|[^A-Za-z0-9_$])as [A-Za-z{[]'
comment_line='^[[:space:]]*(//|\*|/\*|<!--)'
alias_line='^[[:space:]]*(import|export)[[:space:]].*[[:space:]]from[[:space:]]'
kc_scan "$1" "$include_pattern" "$comment_line|$alias_line"

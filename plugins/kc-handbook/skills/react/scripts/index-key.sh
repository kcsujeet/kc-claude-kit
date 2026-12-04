#!/usr/bin/env bash
# react §R3: added `key` props built from a list position (`index`, `idx`, `i`), so each one is checked for a
# list that can reorder, filter or insert.
# Each hit is a line for the topic to judge, not a finding.
#
# Usage: index-key.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

# shellcheck disable=SC2016 # the backticks and ${ are the pattern, not an expansion
# The second form is a template key whose position follows another interpolation (`${row.id}-${i}`).
include_pattern='key=\{([^}]*[^A-Za-z0-9_$.])?(index|idx|i)([^A-Za-z0-9_$]|$)|key=\{`[^`]*\$\{ *(index|idx|i) *\}'
kc_sweep "$1" "$include_pattern"

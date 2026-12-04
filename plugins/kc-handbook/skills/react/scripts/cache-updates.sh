#!/usr/bin/env bash
# react §R13, §R22: added cache invalidations, refetches and patches, so each key is checked against the data
# the write changes; a comment beside one is not proof it is needed.
# Each hit is a line for the topic to judge, not a finding.
#
# Usage: cache-updates.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

include_pattern='(^|[^A-Za-z0-9_$])(invalidateQueries|refetchQueries|resetQueries|setQueryData|setQueriesData)[[:space:]]*\(|(^|[^A-Za-z0-9_$])refetch[[:space:]]*\('
kc_sweep "$1" "$include_pattern"

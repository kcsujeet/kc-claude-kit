#!/usr/bin/env bash
# react §R11: added data calls (`fetch`, `axios`, `useQuery`, `useMutation`) inside a component file, where
# the repo's own read and write hooks belong instead.
# Each hit is a line for the topic to judge, not a finding.
#
# Usage: raw-fetch.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

include_pattern='(^|[^A-Za-z0-9_$.])(fetch|useQuery|useMutation|useInfiniteQuery)[[:space:]]*[(<]|(^|[^A-Za-z0-9_$])axios([.(]|$)'
path_pattern='\.(tsx|jsx)$'
kc_sweep "$1" "$include_pattern" "" "$path_pattern"

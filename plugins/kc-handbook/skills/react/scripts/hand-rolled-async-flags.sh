#!/usr/bin/env bash
# react §R39: a state flag the diff adds that is set true, then false, around an awaited call (a
# refreshing flag around a refetch, a saving flag around a mutation, a loading flag around a fetch).
# The data or mutation library the code awaits usually tracks that state already (fetching, pending,
# error), so the flag re-builds what the call's own result offers, and can drift from it.
#
# Usage: hand-rolled-async-flags.sh <diff-file|-> [repo-root]
# For each `useState` the diff adds in a .ts/.tsx/.js/.jsx file outside tests, reads that file whole
# from repo-root (default: the current directory) and lists the state when its setter is called with
# true and with false and an `await` or `.then(` sits between the first and last of those calls.
# Prints `path:line: text [set true and false around an awaited call]` per hit, the useState line.
# Built for recall: each hit gets a verdict (read the library's own flag, or why it has none).
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" |
  KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ /\.(ts|tsx|js|jsx|mjs|cjs)$/ && $1 !~ ENVIRON["KC_TEST"] && $3 ~ /useState/' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0

while IFS=$'\t' read -r path line text; do
  [ -f "$repo_root/$path" ] || continue
  setter=$(printf '%s\n' "$text" | sed -nE 's/^.*\[[[:space:]]*[A-Za-z_$][A-Za-z0-9_$]*[[:space:]]*,[[:space:]]*([A-Za-z_$][A-Za-z0-9_$]*)[[:space:]]*\][[:space:]]*=[[:space:]]*(React\.)?useState.*$/\1/p')
  [ -n "$setter" ] || continue
  awk -v setter="$setter" -v path="$path" -v line="$line" -v text="$text" '
    # The setter called by its own name: `resetLoading(true)` is not `setLoading(true)`. A `$` in the
    # name is escaped, or the pattern would read it as the end of the line.
    BEGIN {
      setter_pattern = setter
      gsub(/\$/, "\\$", setter_pattern)
      setter_pattern = "(^|[^A-Za-z0-9_$])" setter_pattern
    }
    $0 ~ (setter_pattern "\\(true\\)") { if (!first) first = FNR; last = FNR; on = 1 }
    $0 ~ (setter_pattern "\\(false\\)") { if (!first) first = FNR; last = FNR; off = 1 }
    /(^|[^A-Za-z0-9_$])await[ \t(]|\.then\(/ { awaits[FNR] = 1 }
    END {
      if (!(on && off)) exit
      for (i = first; i <= last; i++) if (i in awaits) { printf "%s:%s: %s [set true and false around an awaited call]\n", path, line, text; exit }
    }
  ' "$repo_root/$path"
done < "$work_dir/added.tsv"

#!/usr/bin/env bash
# react §R42: a component the diff changes calls a data-reading hook that a component beside it (same
# folder or the folder above) already calls, and nothing marks that data fresh: no fresh time on the
# hook, no preset spread into it, no default fresh time on the app's query client. A cache shows the
# data at once, but with no fresh time each mounting caller also fetches it again, so the second
# call costs a request per mount (a field reading the settings its panel already read, a summary
# re-reading the order its page holds, a profile card re-reading the profile its header holds).
#
# Usage: repeated-reads.sh <diff-file|-> [repo-root]
# For each `useX(` call the diff adds in a .tsx/.jsx file outside tests, finds the hook's definition
# in the repo's tracked files and keeps it when that file reads data (`useQuery`, `useInfiniteQuery`,
# `useSWR` or another `...Query(` call) and says nothing of freshness (`staleTime`, `dedupingInterval`,
# or a spread constant preset such as `...LONG_CACHE`). Skipped whole when the app's query client sets
# a default `staleTime`. Prints `path:line: text [also read in <other file>]` per hit.
# Built for recall: each hit gets a verdict (pass the data down, mark it fresh, or why both must fetch).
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
  KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ /\.(tsx|jsx)$/ && $1 !~ ENVIRON["KC_TEST"] && $3 ~ /(^|[^A-Za-z0-9_.])use[A-Z][A-Za-z0-9_]*\(/' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0

git -C "$repo_root" ls-files -- '*.ts' '*.tsx' '*.js' '*.jsx' > "$work_dir/files.txt" 2>/dev/null || true
[ -s "$work_dir/files.txt" ] || exit 0

# A query client whose defaults mark data fresh: a second caller reads the cache without a fetch.
client_files=$(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -l 'new QueryClient(' 2>/dev/null || true)
for client_file in $client_files; do
  if grep -q 'staleTime' "$repo_root/$client_file"; then exit 0; fi
done

is_unmarked_read() {
  local definition=$1
  grep -Eq '(useQuery|useInfiniteQuery|useSWR|[A-Za-z]Query)\(' "$repo_root/$definition" || return 1
  ! grep -Eq 'staleTime|dedupingInterval|\.\.\.[A-Z][A-Z0-9_]*' "$repo_root/$definition"
}

while IFS=$'\t' read -r path line text; do
  hooks=$(printf '%s\n' "$text" | grep -oE '(^|[^A-Za-z0-9_.])use[A-Z][A-Za-z0-9_]*\(' | sed -E 's/^[^u]*//; s/\($//' | sort -u)
  for hook in $hooks; do
    definition=$(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -lE "(function|const|let)[[:space:]]+$hook([^A-Za-z0-9_]|$)" 2>/dev/null | head -n 1 || true)
    [ -n "$definition" ] || continue
    is_unmarked_read "$definition" || continue
    folder=$(dirname "$path")
    parent=$(dirname "$folder")
    other=$(KC_TEST=$KC_TEST_PATHS awk -v folder="$folder" -v parent="$parent" -v path="$path" -v definition="$definition" '
      function dir_of(f) { if (f !~ /\//) return "."; sub(/\/[^\/]*$/, "", f); return f }
      $0 != path && $0 != definition && $0 !~ ENVIRON["KC_TEST"] && (dir_of($0) == folder || dir_of($0) == parent)
    ' "$work_dir/files.txt" | while IFS= read -r candidate; do
      if grep -Eq "(^|[^A-Za-z0-9_.])$hook\(" "$repo_root/$candidate"; then printf '%s\n' "$candidate"; break; fi
    done)
    [ -n "$other" ] || continue
    printf '%s:%s: %s [also read in %s]\n' "$path" "$line" "$text" "$other"
  done
done < "$work_dir/added.tsv"

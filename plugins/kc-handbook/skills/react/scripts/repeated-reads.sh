#!/usr/bin/env bash
# react §R42: a component the diff changes calls a data-reading hook that a component beside it (same
# folder or the folder above) already calls, and nothing marks that data fresh: no fresh time on the
# hook, no preset spread into it, no default fresh time on the app's query client. A cache shows the
# data at once, but with no fresh time a caller that mounts after the first fetch settled fetches it
# again (callers mounting together share the one request in flight): a field opened after its panel
# loaded, a summary re-reading the order its page holds, a profile card re-reading its header's profile.
#
# Usage: repeated-reads.sh <diff-file|-> [repo-root]
# For each `useX(` call the diff adds in a .tsx/.jsx file outside tests, finds the hook's definition
# in the repo's tracked files and keeps it when that file reads data (`useQuery`, `useInfiniteQuery`,
# `useSWR` or another `...Query(` call) and says nothing of freshness (`staleTime`, `dedupingInterval`,
# or a spread constant preset such as `...LONG_CACHE`). Skipped whole when every query client sets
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

# Test code and mocks are left out: a mock of a hook would stand in for its real definition.
git -C "$repo_root" ls-files -- '*.ts' '*.tsx' '*.js' '*.jsx' 2>/dev/null |
  KC_TEST=$KC_TEST_PATHS awk '$0 !~ ENVIRON["KC_TEST"]' > "$work_dir/files.txt" || true
[ -s "$work_dir/files.txt" ] || exit 0

# Query clients whose defaults mark data fresh: a second caller reads the cache without a fetch. Skip
# only when every client does, so a test helper's client cannot speak for the app's.
client_files=$(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -l 'new QueryClient(' 2>/dev/null || true)
if [ -n "$client_files" ]; then
  every_client_fresh=1
  for client_file in $client_files; do
    grep -q 'staleTime' "$repo_root/$client_file" || every_client_fresh=0
  done
  [ "$every_client_fresh" = 0 ] || exit 0
fi

# One pass over the repo: `<hook>\t<file>` for each hook definition, instead of one grep per call.
(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -HoE '(function|const|let)[[:space:]]+use[A-Z][A-Za-z0-9_]*' 2>/dev/null || true) |
  awk '{ file = $0; sub(/:.*/, "", file); hook = $NF; if (!(hook in seen)) { seen[hook] = 1; print hook "\t" file } }' > "$work_dir/definitions.tsv"

# The hook's own body: from its definition to the next hook defined in the file, so a sibling hook's
# fresh time does not speak for it.
get_hook_body() {
  local hook=$1 definition=$2
  awk -v hook="$hook" '
    $0 ~ "(function|const|let)[[:space:]]+use[A-Z]" { in_body = ($0 ~ "(function|const|let)[[:space:]]+" hook "([^A-Za-z0-9_]|$)") }
    in_body
  ' "$repo_root/$definition"
}

is_unmarked_read() {
  local body
  body=$(get_hook_body "$1" "$2")
  grep -Eq '(useQuery|useInfiniteQuery|useSWR|[A-Za-z]Query)\(' <<<"$body" || return 1
  ! grep -Eq 'staleTime|dedupingInterval|\.\.\.[A-Z][A-Z0-9_]*' <<<"$body"
}

while IFS=$'\t' read -r path line text; do
  hooks=$(printf '%s\n' "$text" | grep -oE '(^|[^A-Za-z0-9_.])use[A-Z][A-Za-z0-9_]*\(' | sed -E 's/^[^u]*//; s/\($//' | sort -u)
  for hook in $hooks; do
    definition=$(awk -F '\t' -v hook="$hook" '$1 == hook { print $2; exit }' "$work_dir/definitions.tsv")
    [ -n "$definition" ] || continue
    is_unmarked_read "$hook" "$definition" || continue
    folder=$(dirname "$path")
    parent=$(dirname "$folder")
    # Files beside the changed one (same folder or the one above), not itself, not the hook's own file.
    also_read_in=$(KC_TEST=$KC_TEST_PATHS awk -v folder="$folder" -v parent="$parent" -v path="$path" -v definition="$definition" '
      function get_folder(file) { if (file !~ /\//) return "."; sub(/\/[^\/]*$/, "", file); return file }
      {
        is_other_file = $0 != path && $0 != definition && $0 !~ ENVIRON["KC_TEST"]
        is_beside = get_folder($0) == folder || get_folder($0) == parent
        if (is_other_file && is_beside) print
      }
    ' "$work_dir/files.txt" | while IFS= read -r candidate; do
      if grep -Eq "(^|[^A-Za-z0-9_.])$hook\(" "$repo_root/$candidate"; then printf '%s\n' "$candidate"; break; fi
    done)
    [ -n "$also_read_in" ] || continue
    printf '%s:%s: %s [also read in %s]\n' "$path" "$line" "$text" "$also_read_in"
  done
done < "$work_dir/added.tsv"

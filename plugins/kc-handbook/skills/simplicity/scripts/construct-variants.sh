#!/usr/bin/env bash
# simplicity §P13: counts how many files write a job each way, so the choice between a repo's
# variants of one construct is made with numbers and asked, not picked silently. A lookup, not a
# diff sweep: it takes one pattern per variant. The model names the job's variants (each way the
# repo might do it); this script counts them and says whether to follow or ask.
#
# Usage: construct-variants.sh [--root <repo>] [--in <pathspec>]... <label>=<extended regex>...
#   --root   the repo to count in (default: the current directory); must be a git work tree
#   --in     a git pathspec the count is limited to (repeatable; default: the whole repo)
#   <label>=<regex>   one variant: a short name and the `git grep -E` pattern that finds it; give
#                     two or more, one per way the job could be written
#
# Prints one line per variant, most files first: `<files><TAB><label><TAB>e.g. <up to 3 paths>`,
# then one verdict line:
#   verdict: ask: <n> variants in use (...)   two or more ways are in use: recommend one with these
#                                             counts and ask the person before writing it; the most
#                                             common is not always the right one
#   verdict: follow: <label> (<n> files)      one way is in use: write it that way
#   verdict: none                             no variant matched: check the patterns, then ask
# Counts tracked files only. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
usage() { echo "usage: $script_name [--root <repo>] [--in <pathspec>]... <label>=<regex> <label>=<regex>..." >&2; exit 2; }

repo_root=.
pathspecs=()
variants=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) [ "$#" -ge 2 ] || usage; repo_root=$2; shift 2 ;;
    --in) [ "$#" -ge 2 ] || usage; pathspecs+=("$2"); shift 2 ;;
    *=*) variants+=("$1"); shift ;;
    *) usage ;;
  esac
done
[ "${#variants[@]}" -ge 2 ] || { echo "$script_name: give two or more variants: one <label>=<regex> per way the job could be written" >&2; exit 2; }
git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "$script_name: not a git work tree: $repo_root" >&2; exit 2; }
[ "${#pathspecs[@]}" -gt 0 ] || pathspecs=(.)

max_examples=3
rows=""
for variant in "${variants[@]}"; do
  label=${variant%%=*}
  pattern=${variant#*=}
  { [ -n "$label" ] && [ -n "$pattern" ]; } || usage
  # git grep exits 1 when nothing matches; only a status above 1 is an error.
  set +e
  files=$(git -C "$repo_root" grep -l -I -E --no-color -e "$pattern" -- "${pathspecs[@]}")
  grep_status=$?
  set -e
  [ "$grep_status" -le 1 ] || { echo "$script_name: git grep failed on $label=$pattern" >&2; exit 2; }
  file_count=$(printf '%s' "$files" | grep -c . || true)
  examples=$(printf '%s\n' "$files" | { grep . || true; } | head -n "$max_examples" | paste -sd ',' - | sed 's/,/, /g')
  rows+="$file_count"$'\t'"$label"$'\t'"e.g. ${examples:--}"$'\n'
done

sorted=$(printf '%s' "$rows" | sort -t $'\t' -k1,1nr -k2,2)
printf '%s\n' "$sorted"
in_use=$(printf '%s\n' "$sorted" | awk -F '\t' '$1 > 0')
in_use_count=$(printf '%s' "$in_use" | grep -c . || true)
summary=$(printf '%s\n' "$in_use" | awk -F '\t' '$1 > 0 { printf "%s%s %d", (n++ ? ", " : ""), $2, $1 }')
if [ "$in_use_count" -ge 2 ]; then
  echo "verdict: ask: $in_use_count variants in use ($summary); recommend one with these counts and ask before writing it"
elif [ "$in_use_count" -eq 1 ]; then
  sole_variant=$(printf '%s\n' "$in_use" | awk -F '\t' '{ print $2 " (" $1 " files)" }')
  echo "verdict: follow: $sole_variant"
else
  echo "verdict: none"
fi

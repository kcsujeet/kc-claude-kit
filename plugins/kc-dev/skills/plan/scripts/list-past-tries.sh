#!/usr/bin/env bash
# Lists what was tried before on a part of the code, dropped approaches included. `git log` shows only what was merged; an
# approach somebody gave up on lives in a pull request that was closed, or in the commits a squash hid.
#
# Usage: list-past-tries.sh [--search "<words>"]... [<path>...]
#   --search   words to look for in every pull request, such as the name of the feature; use more than one wording
#   <path>     a file or folder: the pull requests that changed it, merged or not
# Prints each pull request, those closed without a merge first, with its commits in order. `<- changed course?` marks a
# commit whose title says it replaces, drops or takes back something. Read those commits, and write down for each approach
# why it was dropped. Run it from the repo; it only reads. Exits 1 when GitHub cannot be read, 2 on a usage error.
set -euo pipefail

MAX_PULLS=60 # commits are read for this many, dropped ones first
MAX_CLOSED=300 # closed ones whose files are looked at

usage() { echo 'usage: list-past-tries.sh [--search "<words>"]... [<path>...]' >&2; exit 2; }
searches=() paths=()
while [ $# -gt 0 ]; do
  case "$1" in
    --search) [ -n "${2:-}" ] || usage; searches+=("$2"); shift ;;
    -*) usage ;;
    *) paths+=("$1") ;;
  esac
  shift
done
[ $((${#searches[@]} + ${#paths[@]})) -gt 0 ] || usage
git rev-parse --show-toplevel > /dev/null 2>&1 || { echo "list-past-tries.sh: not inside a git repo" >&2; exit 1; }

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
row='[.number, (if .state == "MERGED" then "merged" elif .state == "OPEN" then "open" else "closed, not merged" end), ((.closedAt // "")[0:10]), .title] | @tsv'
stop() { echo "list-past-tries.sh: GitHub could not be read: $(tail -1 "$work_dir/error")" >&2; exit 1; }

: > "$work_dir/found"
for words in ${searches[@]+"${searches[@]}"}; do
  gh pr list --state all --search "$words" --limit 100 --json number,state,closedAt,title -q ".[] | $row" >> "$work_dir/found" 2> "$work_dir/error" || stop
done
if [ "${#paths[@]}" -gt 0 ]; then
  for path in "${paths[@]}"; do
    follow=(); [ ! -f "$path" ] || follow=(--follow)
    # A squash ends its title with the number, a merge starts with it.
    git log ${follow[@]+"${follow[@]}"} --format='%cs%x09%s' -- "$path" |
      perl -ne 'print "$3\tmerged\t$1\t$2\n" if /^(\S+)\t(.*\(#(\d+)\))$/ || /^(\S+)\t(Merge pull request #(\d+) .*)$/' >> "$work_dir/found"
  done
  printf '%s\n' "${paths[@]}" | sed 's#^\./##; s#/$##' > "$work_dir/paths"
  gh pr list --state closed --search "is:unmerged" --limit "$MAX_CLOSED" --json number,state,closedAt,title,files \
    -q ".[] | . as \$pull | .files[].path as \$path | \$path + \"\\t\" + (\$pull | $row)" > "$work_dir/closed" 2> "$work_dir/error" || stop
  awk -F '\t' 'NR == FNR { wanted[$0]; next }
    { for (path in wanted) if ($1 == path || index($1, path "/") == 1) { sub(/^[^\t]*\t/, ""); print; break } }' "$work_dir/paths" "$work_dir/closed" >> "$work_dir/found"
fi

# Each once, the dropped ones first, then the newest.
awk -F '\t' '!seen[$1]++ { print ($2 ~ /^closed/ ? 0 : 1) "\t" $0 }' "$work_dir/found" | sort -t "$(printf '\t')" -k1,1n -k2,2nr | cut -f 2- > "$work_dir/pulls"
count=$(grep -c . "$work_dir/pulls" || true)
[ "$count" -gt 0 ] || { echo "no pull request found; try other words before you say nothing was tried"; exit 0; }

head -n "$MAX_PULLS" "$work_dir/pulls" > "$work_dir/read"
while IFS=$'\t' read -r number state date title; do
  printf '#%s %s %s %s\n' "$number" "$state" "$date" "$title"
  gh api "repos/{owner}/{repo}/pulls/$number/commits" --paginate -q '.[] | "\(.commit.author.date[0:10]) \(.sha[0:10]) \(.commit.message | split("\n")[0])"' < /dev/null > "$work_dir/commits" 2> "$work_dir/error" || stop
  awk '{ mark = $3 != "Merge" && tolower($0) ~ /instead|revert|replac|rather than|back to|switch|undo|drop|remove|delete/ ? "   <- changed course?" : ""; print "    " $0 mark }' "$work_dir/commits"
done < "$work_dir/read"

printf '\n%s pull requests, %s of them closed without a merge\n' "$count" "$(cut -f 2 "$work_dir/pulls" | grep -c '^closed' || true)"
[ "$count" -le "$MAX_PULLS" ] || echo "not read, use narrower words: $(tail -n +$((MAX_PULLS + 1)) "$work_dir/pulls" | cut -f 1 | sed 's/^/#/' | paste -sd ' ' -)"
[ "${#paths[@]}" -eq 0 ] || echo "for the paths, the last $MAX_CLOSED closed ones were checked; --search finds older ones"

#!/usr/bin/env bash
# Lists what was tried before on a part of the code, dropped approaches included. `git log` shows only what was merged; an
# approach somebody gave up on lives in a pull request that was closed, or in the commits a squash hid.
#
# Usage: list-past-tries.sh [--repo <owner/name>]... [--search "<words>"]... [<path>...]
#   --search   words to look for in every pull request: the topic, a file's name, a ticket's number; repeat it
#   --repo     search this repo too, such as the other half of the product
#   <path>     a file or folder of this repo: the pull requests that changed it, under its earlier names too
# Prints each pull request, those closed without a merge first, with its commits in order. `<- changed course?` marks a
# commit whose title says it replaces, drops or takes back something. Then what the list may lack. Read them, and write down
# for each approach why it was dropped. Run it from the repo; it only reads. Exits 1 when GitHub or the repo cannot be
# read, 2 on a usage error.
set -euo pipefail

MAX_PULLS=60 # commits are read for this many, dropped ones first
MAX_CLOSED=300 # closed ones whose files are looked at
MAX_FOUND=100 # for one search
script_dir=$(cd "$(dirname "$0")" && pwd)

usage() { echo 'usage: list-past-tries.sh [--repo <owner/name>]... [--search "<words>"]... [<path>...]' >&2; exit 2; }
die() { echo "list-past-tries.sh: $1" >&2; exit 1; }
searches=() paths=() repos=("")
while [ $# -gt 0 ]; do
  case "$1" in
    --search) [ -n "${2:-}" ] || usage; searches+=("$2"); shift ;;
    --repo) [ -n "${2:-}" ] || usage; repos+=("$2"); shift ;;
    -*) usage ;;
    *) paths+=("$1") ;;
  esac
  shift
done
[ $((${#searches[@]} + ${#paths[@]})) -gt 0 ] || usage
[ "${#repos[@]}" -eq 1 ] || [ "${#searches[@]}" -gt 0 ] || usage
root=$(git rev-parse --show-toplevel 2> /dev/null) || die "not inside a git repo"

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
stop() { die "GitHub could not be read: $(tail -1 "$work_dir/error")"; }
: > "$work_dir/found"; : > "$work_dir/names"; : > "$work_dir/closed"; : > "$work_dir/notes"
note() { echo "$1" >> "$work_dir/notes"; }
# A row: the repo (`-` for this one), number, state, date, title.
row='[(.number | tostring), (if .state == "MERGED" then "merged" elif .state == "OPEN" then "open" else "closed, not merged" end), (if (.closedAt // "") == "" then "-" else .closedAt[0:10] end), .title] | @tsv'

for repo in "${repos[@]}"; do
  in_repo=(); [ -z "$repo" ] || in_repo=(-R "$repo")
  for words in ${searches[@]+"${searches[@]}"}; do
    gh pr list ${in_repo[@]+"${in_repo[@]}"} --state all --search "$words" --limit "$MAX_FOUND" --json number,state,closedAt,title -q ".[] | \"${repo:--}\\t\" + ($row)" > "$work_dir/some" 2> "$work_dir/error" || stop
    cat "$work_dir/some" >> "$work_dir/found"
    [ "$(wc -l < "$work_dir/some")" -lt "$MAX_FOUND" ] || note "\"$words\" has more than $MAX_FOUND pull requests${repo:+ in $repo}; use narrower words"
  done
done

if [ "${#paths[@]}" -gt 0 ]; then
  base=$(bash "$script_dir/../../../scripts/default-branch.sh" 2> /dev/null) || base=HEAD
  log() { git -C "$root" -c core.quotePath=false log "$@"; }
  for path in "${paths[@]}"; do
    # GitHub names a file from the top of the repo, so find the real place of the nearest folder that exists.
    folder=$path rest=''
    while [ ! -d "$folder" ]; do rest=/$(basename "$folder")$rest; folder=$(dirname "$folder"); done
    full=$(cd "$folder" && pwd -P)$rest
    case "$full" in
      "$root") name=. ;;
      "$root"/*) name=${full#"$root"/} ;;
      *) die "$path is outside $root" ;;
    esac
    : > "$work_dir/some"
    [ -d "$full" ] || log --follow --name-only --format= -- "$name" > "$work_dir/some"
    [ -s "$work_dir/some" ] || [ -n "$(log -1 --format=%h -- "$name")" ] || note "git has never known $path; check the name"
    { echo "$name"; cat "$work_dir/some"; } | awk 'NF && !seen[$0]++' >> "$work_dir/names"
  done
  while IFS= read -r name; do
    # First parent with -m, since a merge without conflicts is otherwise left out; HEAD for what is not on the main branch.
    { log -m --first-parent --format='%cs%x09%s' "$base" -- "$name"
      log --format='%cs%x09%s' -- "$name"; } |
      perl -ne 'print "-\t$3\tmerged\t$1\t$2\n" if /^(\S+)\t(.*\(#(\d+)\))$/ || /^(\S+)\t(Merge pull request #(\d+) .*)$/' >> "$work_dir/found"
  done < "$work_dir/names"
  gh pr list --state closed --search "is:unmerged" --limit "$MAX_CLOSED" --json number,state,closedAt,title,files,changedFiles \
    -q ".[] | . as \$pull | (if .changedFiles > (.files | length) then \"\\(.number)\\tcut\" else empty end), (.files[].path as \$path | \$path + \"\\t-\\t\" + (\$pull | $row))" > "$work_dir/closed" 2> "$work_dir/error" || stop
  awk -F '\t' 'NR == FNR { wanted[$0]; next }
    NF > 2 { for (name in wanted) if (name == "." || $1 == name || index($1, name "/") == 1) { sub(/^[^\t]*\t/, ""); print; break } }' "$work_dir/names" "$work_dir/closed" >> "$work_dir/found"
  note "for the paths, the last $MAX_CLOSED closed ones were looked at; --search finds older ones"
  cut_ones=$(awk -F '\t' 'NF == 2 { print "#" $1 }' "$work_dir/closed" | paste -sd ' ' -)
  [ -z "$cut_ones" ] || note "too many files to see all of them: $cut_ones"
  note "a pull request merged by rebase carries no number in git; --search finds it"
fi

label() { if [ "$1" = - ]; then echo "#$2"; else echo "$1#$2"; fi; }
# Each once: the dropped ones, the open ones, then the merged ones, the newest first.
awk -F '\t' '!seen[$1, $2]++ { print ($3 ~ /^closed/ ? 0 : $3 == "open" ? 1 : 2) "\t" $0 }' "$work_dir/found" | sort -t "$(printf '\t')" -k1,1n -k5,5r -k3,3nr | cut -f 2- > "$work_dir/pulls"
found_count=$(grep -c . "$work_dir/pulls" || true)
count=$found_count
head -n "$MAX_PULLS" "$work_dir/pulls" > "$work_dir/read"
while IFS=$'\t' read -r repo number state date title; do
  label=$(label "$repo" "$number")
  where=$repo; [ "$repo" != - ] || where='{owner}/{repo}'
  if ! gh api "repos/$where/pulls/$number/commits" --paginate -q '.[] | "\(.commit.author.date[0:10]) \(.sha[0:10]) \(.commit.message | split("\n")[0])"' < /dev/null > "$work_dir/commits" 2> "$work_dir/error"; then
    grep -q 'HTTP 404' "$work_dir/error" || stop
    note "named in git but no pull request here: $label $title"
    count=$((count - 1))
    continue
  fi
  printf '%s %s %s %s\n' "$label" "$state" "$date" "$title"
  awk '{ mark = $3 != "Merge" && tolower($0) ~ /instead|revert|replac|rather than|back to|switch|undo|drop|remove|delete/ ? "   <- changed course?" : ""; print "    " $0 mark }' "$work_dir/commits"
done < "$work_dir/read"

[ "$count" -gt 0 ] || echo "no pull request found; try other words before you say nothing was tried"
printf '\n%s pull requests, %s of them closed without a merge\n' "$count" "$(cut -f 3 "$work_dir/pulls" | grep -c '^closed' || true)"
[ "$found_count" -le "$MAX_PULLS" ] || note "commits not read, use narrower words: $(tail -n +$((MAX_PULLS + 1)) "$work_dir/pulls" | while IFS=$'\t' read -r repo number _; do label "$repo" "$number"; done | paste -sd ' ' -)"
cat "$work_dir/notes"

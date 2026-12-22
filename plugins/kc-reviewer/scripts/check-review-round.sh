#!/usr/bin/env bash
# Closes one review round (code-review §G13): every dispatched report is in with its REVIEW: and FINDINGS: lines,
# each finding has a severity and a path:line that exists at the reviewed content, and the repo did not change
# while the round was open. Then it lifts the edit lock (review-lock.sh) and writes verdicts/verification.txt.
#
# Usage: check-review-round.sh [--bugs] <round-dir> <repo-root> [<other-root>...]
#   --bugs         One bug reviewer, on a later change that adds a risk (kc-process's next-review.sh): only
#                  bugs-1 is asked for.
#   <round-dir>    verdicts/<reviewer>.txt per dispatch, review.diff, changed-files.txt, meta.env.
#   <other-root>   Another repo the change spans; a finding may cite a file there.
# A full path inside a root is first cut, in the saved reports, to the path the report should have cited.
# Prints one line per problem and exits 1; 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/findings.sh
. "$scripts_dir/lib/findings.sh"
usage() { echo "usage: $script_name [--bugs] <round-dir> <repo-root> [<other-root>...]" >&2; exit 2; }

kind=full
if [ "${1:-}" = --bugs ]; then kind=bugs; shift; fi
[ "$#" -ge 2 ] || usage
round_dir=$1
repo_root=$2
shift 2
for required in review.diff changed-files.txt meta.env; do
  [ -f "$round_dir/$required" ] || { echo "$script_name: no $round_dir/$required" >&2; exit 2; }
done
# The reviewed content: the working tree the round gathered, else the head commit.
reviewed=$(sed -nE "s/^TREE='?([0-9a-f]{40})'?$/\1/p" "$round_dir/meta.env" | head -n 1)
[ -n "$reviewed" ] || reviewed=$(sed -nE "s/^HEAD_SHA='?([0-9a-f]{40})'?$/\1/p" "$round_dir/meta.env" | head -n 1)
[ -n "$reviewed" ] || { echo "$script_name: $round_dir/meta.env names no TREE or HEAD_SHA" >&2; exit 2; }

if [ "$kind" = bugs ]; then
  reviewers=bugs-1
else
  selected=$(bash "$scripts_dir/select-topics.sh" "$round_dir/review.diff" "$round_dir/changed-files.txt" "$repo_root") || exit 2
  reviewers=$(sed -n 's/^reviewer: \([^:]*\):.*/\1/p' <<< "$selected")
fi

# has_line <path> <line> <other-root>...: the line is in the reviewed content, or in another root's file.
has_line() {
  local path=$1 line=$2 root count
  shift 2
  [ "$line" -ge 1 ] || return 1
  count=$(git -C "$repo_root" cat-file -p "$reviewed:$path" 2>/dev/null | grep -c '' || true)
  [ "$line" -gt "${count:-0}" ] || return 0
  for root in "$@"; do
    [ -f "$root/${path#"$(basename "$root")/"}" ] || continue
    [ "$line" -gt "$(grep -c '' < "$root/${path#"$(basename "$root")/"}")" ] || return 0
  done
  return 1
}

# cut_root <report> <root> <prefix>: writes each full path under <root> in the report as <prefix> and the path inside it.
# The root is tried as the disk has it first: the path it was given by can be the tail of that one.
cut_root() {
  local report=$1 root=$2 prefix=$3 text folder
  [ -d "$root" ] || return 0
  text=$(cat "$report")
  for folder in "$(cd "$root" && pwd -P)/" "$(cd "$root" && pwd)/"; do text=${text//"$folder"/"$prefix"}; done
  printf '%s\n' "$text" > "$report"
}

while IFS= read -r report; do
  cut_root "$report" "$repo_root" ""
  for root in "$@"; do cut_root "$report" "$root" "$(basename "$root")/"; done
done < <(list_round_reports "$round_dir")

problems=()
# check_findings <name> <report> <other-root>...: adds to problems each bad line and each place that is not there.
check_findings() {
  local name=$1 report=$2 bad_line path line
  shift 2
  while IFS=$'\t' read -r _ bad_line; do
    [ -z "$bad_line" ] || problems+=("$name: not a finding line: $bad_line")
  done < <(list_bad_findings "$report")
  while IFS=$'\t' read -r path line; do
    [ -z "$path" ] || has_line "$path" "$line" "$@" || problems+=("$name: $path:$line is not in the reviewed content: cite a line that is there, or drop the finding")
  done < <(list_findings "$report" | awk -F '\t' '{ print $3 "\t" $4 }')
}

for name in $reviewers; do
  report=$round_dir/verdicts/$name.txt
  if [ ! -f "$report" ]; then problems+=("$name: no report (verdicts/$name.txt): save it with save-review-reports.sh"); continue; fi
  grep -qx "REVIEW: $name" "$report" || problems+=("$name: no 'REVIEW: $name' line")
  grep -q '^FINDINGS:' "$report" || problems+=("$name: no 'FINDINGS:' line")
  check_findings "$name" "$report" "$@"
done
[ ! -f "$round_dir/skeptic.txt" ] || check_findings skeptic "$round_dir/skeptic.txt" "$@"

# A guard reads a command's text, never what a script it starts writes, so the content is compared as well.
locked_tree=$(sed -n 's/^tree=//p' "$round_dir/review.lock" 2>/dev/null | head -n 1 || true)
if [ -n "$locked_tree" ]; then
  now_tree=$(cd "$repo_root" && bash "$scripts_dir/tree-hash.sh")
  changed=$(cd "$repo_root" && bash "$scripts_dir/tree-changes.sh" "$locked_tree" "$now_tree" | head -n 20 | paste -sd ' ' -)
  [ -z "$changed" ] || problems+=("the repo changed while the round was open: $changed. The reports graded other content: put it back (review-lock.sh set-aside $round_dir), or tell the person how each file changed and start the round again")
fi

if [ "${#problems[@]}" -gt 0 ]; then
  printf '%s\n' "${problems[@]}"
  exit 1
fi
rm -f "$round_dir/review.lock"
# The fix lines written before this round closed are ones it has seen (kc-process's next-review.sh).
[ ! -f "$round_dir/../fixes.txt" ] || cp "$round_dir/../fixes.txt" "$round_dir/fixes-reviewed.txt"
printf 'SOURCE: %s\nROUND: %s\nREVIEWERS: %s\n' "$script_name" "$kind" "$(printf '%s' "$reviewers" | tr '\n' ',' | sed 's/,$//')" | tee "$round_dir/verdicts/verification.txt"

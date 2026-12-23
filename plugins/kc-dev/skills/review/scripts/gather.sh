#!/usr/bin/env bash
# Saves a change to one folder, so every reviewer reads the same thing, and runs the scans over it.
#
# Usage: gather.sh (<pr number> | --branch [<base>]) --out <dir>
#   <pr number>       a pull request of the current directory's repo; its head must be checked out or fetched
#   --branch <base>   the current branch and its uncommitted edits, from where it left <base>
#                     (default: origin's default branch)
#
# Writes to <dir>: change.diff, files.txt (changed paths) and scans.txt (what each scan in scans/ printed:
# lines that often hold a problem, each to be judged). Prints the head commit, the size (small or full), why,
# and the rules pages the changed files call for.
# Small is at most 5 files and 200 changed lines outside tests, with none of the risky paths below.
# Exits 1 when the change cannot be read, 2 on a usage error.
set -euo pipefail

readonly SMALL_FILES=5 SMALL_LINES=200 SCAN_LINES=60 PARALLEL_SCANS=8
readonly TEST_PATHS='(\.(test|spec)\.[A-Za-z0-9]+$|_(test|spec)\.[A-Za-z0-9]+$|(^|/)(tests?|spec|__tests__|e2e)/)'
readonly RISKY_PATHS='(^|/)(migrations?|migrate)/|schema\.(rb|sql|prisma)$|\.sql$|auth|login|password|permission|polic(y|ies)|token|payment|billing|charge|refund|checkout|openapi|graphql|webhook'
script_dir=$(cd "$(dirname "$0")" && pwd)
plugin_root=$(cd "$script_dir/../../.." && pwd)

usage() { echo "usage: gather.sh (<pr number> | --branch [<base>]) --out <dir>" >&2; exit 2; }
fail() { echo "gather.sh: $1" >&2; exit 1; }

pr_number="" branch_mode="" base="" out_dir=""
while [ $# -gt 0 ]; do
  case "$1" in
    --branch) branch_mode=1; case "${2:-}" in '' | -*) ;; *) base=$2; shift ;; esac ;;
    --out) out_dir=${2:-}; [ -n "$out_dir" ] || usage; shift ;;
    '' | *[!0-9]*) usage ;;
    *) pr_number=$1 ;;
  esac
  shift
done
[ -n "$out_dir" ] || usage
[ -n "$pr_number$branch_mode" ] || usage
[ -z "$pr_number" ] || [ -z "$branch_mode" ] || usage

repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || fail "not inside a git repo"
cd "$repo_root"
case "$out_dir" in /*) ;; *) fail "--out must be a full path" ;; esac
case "$out_dir/" in "$(pwd -P)"/* | "$repo_root"/*) fail "--out must be outside the repo" ;; esac
mkdir -p "$out_dir"

if [ -n "$pr_number" ]; then
  head=$(gh pr view "$pr_number" --json headRefOid --jq .headRefOid) || fail "cannot read pull request $pr_number"
  gh pr diff "$pr_number" --color never > "$out_dir/change.diff" || fail "cannot read the diff of pull request $pr_number"
  [ "$(git rev-parse HEAD)" = "$head" ] ||
    echo "note: the checkout is not at this head; run 'git fetch origin pull/$pr_number/head' and read files with 'git show $head:<path>'"
else
  [ -n "$base" ] || base=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD) || fail "no default branch found; name one after --branch"
  head=$(git rev-parse HEAD)
  start=$(git merge-base "$base" HEAD) || fail "no common history with $base"
  # A copy of the index holds the uncommitted and untracked files, so the real index is not touched.
  index_copy=$(mktemp)
  trap 'rm -f "$index_copy"' EXIT
  cp "$(git rev-parse --git-path index)" "$index_copy"
  GIT_INDEX_FILE=$index_copy git add -A
  GIT_INDEX_FILE=$index_copy git diff --cached --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$start" > "$out_dir/change.diff"
fi
git apply --numstat "$out_dir/change.diff" > "$out_dir/numstat.txt" 2>/dev/null || true
cut -f3- "$out_dir/numstat.txt" > "$out_dir/files.txt"
[ -s "$out_dir/files.txt" ] || fail "the change is empty"

# Each scan stands alone, so they run side by side, PARALLEL_SCANS at a time; the output keeps their order.
started=0
scans_tmp=$(mktemp -d "$out_dir/scans.XXXXXX")
for scan in "$plugin_root"/skills/review/scans/*/*.sh; do
  scan_args=("$out_dir/change.diff")
  ! grep -q 'repo-root' "$scan" || scan_args+=("$repo_root")
  bash "$scan" "${scan_args[@]}" > "$scans_tmp/$(basename "$(dirname "$scan")")-$(basename "$scan" .sh)" 2>&1 ||
    echo "this scan failed" >> "$scans_tmp/$(basename "$(dirname "$scan")")-$(basename "$scan" .sh)" &
  started=$((started + 1))
  [ $((started % PARALLEL_SCANS)) -ne 0 ] || wait
done
wait
for scan_output in "$scans_tmp"/*; do
  [ -s "$scan_output" ] || continue
  hits=$(grep -c '' "$scan_output")
  echo "## $(basename "$scan_output") ($hits)"
  head -n "$SCAN_LINES" "$scan_output"
  [ "$hits" -le "$SCAN_LINES" ] || echo "... $((hits - SCAN_LINES)) more: run skills/review/scans/$(basename "$scan_output" | sed 's#-#/#').sh yourself"
done > "$out_dir/scans.txt"
rm -rf "$scans_tmp"

read -r counted_files counted_lines < <(awk -F '\t' -v tests="$TEST_PATHS" '$3 !~ tests { files++; lines += $1 + $2 } END { print files + 0, lines + 0 }' "$out_dir/numstat.txt")
risky_path=$(grep -vE "$TEST_PATHS" "$out_dir/files.txt" | grep -iE -m 1 "$RISKY_PATHS" || true)
size=small
if [ "$counted_files" -gt "$SMALL_FILES" ] || [ "$counted_lines" -gt "$SMALL_LINES" ] || [ -n "$risky_path" ]; then size=full; fi

echo "head: $head"
echo "size: $size ($counted_files files and $counted_lines lines outside tests${risky_path:+; risky: $risky_path})"
echo "scan hits: $(grep -vc '^## \|^\.\.\. ' "$out_dir/scans.txt" || true)"
while IFS= read -r changed_path; do
  [ ! -f "$changed_path" ] || bash "$plugin_root/scripts/pages-for.sh" "$changed_path"
done < "$out_dir/files.txt" | sort -u | sed 's/^/rules: /'

#!/usr/bin/env bash
# Fails when the banned word (the kit's old name for a review topic's checkpoint) is left in a tracked
# file or file name: whole-word, case-insensitive, in its plural and past-tense forms, and as a part
# of a name joined by a hyphen, underscore, dot or slash (kc-<word>s, <word>_report). CHANGELOG.md
# files keep their history and docs/restructure-plan.md is the plan that retired the word; neither is
# read. The name of this check (check-no-gate-word) is the one place the word may stay.
#
# Usage: check-no-gate-word.sh [<repo root>]
#   Reads the files git tracks in <repo root> (default: the current directory), skipping binary files.
#   Prints one line per hit as <file>:<line>: <text> and exits 1 when there is any, 0 when none, 2 on
#   a usage error.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -le 1 ] || { echo "usage: $script_name [<repo root>]" >&2; exit 2; }
repo_root=${1:-.}
git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "$script_name: $repo_root is not a git work tree" >&2; exit 2; }

# The word is built from two halves so this file does not hold it.
banned="ga""te"
own_name="check-no-${banned}-word"
pattern="(^|[^a-z])(${banned}(s|d)?|ga""ting)([^a-z]|$)"

hits=0
while IFS= read -r -d '' path; do
  case "$path" in
    CHANGELOG.md | */CHANGELOG.md | docs/restructure-plan.md) continue ;;
  esac
  name_without_own=${path//$own_name/}
  if printf '%s' "$name_without_own" | tr '[:upper:]' '[:lower:]' | grep -Eq "$pattern"; then
    echo "$path: the file name holds the banned word"
    hits=$((hits + 1))
  fi
  [ -f "$repo_root/$path" ] || continue
  grep -Iq . "$repo_root/$path" 2>/dev/null || continue
  found=$(awk -v pattern="$pattern" -v own="$own_name" -v file="$path" '
    { line = tolower($0); gsub(own, "", line) }
    line ~ pattern { printf "%s:%d: %s\n", file, FNR, substr($0, 1, 160) }' "$repo_root/$path")
  if [ -n "$found" ]; then
    printf '%s\n' "$found"
    hits=$((hits + $(printf '%s\n' "$found" | grep -c .)))
  fi
done < <(git -C "$repo_root" ls-files -z)

if [ "$hits" -gt 0 ]; then
  echo "$script_name: $hits hit(s). Say what the thing is: a topic, a reviewer, a check, a guard, a record." >&2
  exit 1
fi
echo "no banned word left in tracked files"

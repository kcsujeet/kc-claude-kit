#!/usr/bin/env bash
# Fails when the word the kit retired (its old name for a review checkpoint) is left in a tracked file
# or file name: whole word, any case, also as a part of a name joined by a hyphen, underscore, dot or
# slash (kc-<word>s, <word>_report). CHANGELOG.md files keep their history and are not read.
#
# Usage: check-retired-words.sh [<repo root>]
#   Reads the files git tracks in <repo root> (default: the current directory), skipping binary files.
#   Prints one line per hit as <file>:<line>: <text> and exits 1 when there is any, 0 when none, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -le 1 ] || { echo "usage: $script_name [<repo root>]" >&2; exit 2; }
repo_root=${1:-.}
git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "$script_name: $repo_root is not a git work tree" >&2; exit 2; }

readonly HIT_TEXT_WIDTH=160 # one hit stays one readable log line
# The word is built from two halves so this file does not hold it.
retired="ga""te"
pattern="(^|[^a-z])(${retired}(s|d)?|ga""ting)([^a-z]|\$)"
hits=0

while IFS= read -r -d '' path; do
  case "$path" in CHANGELOG.md | */CHANGELOG.md) continue ;; esac
  if grep -Eiq "$pattern" <<< "$path"; then
    echo "$path: the file name holds the retired word"
    hits=$((hits + 1))
  fi
  [ -f "$repo_root/$path" ] || continue
  while IFS= read -r hit; do
    line_text=${hit#*:}
    echo "$path:${hit%%:*}: ${line_text:0:HIT_TEXT_WIDTH}"
    hits=$((hits + 1))
  done < <(grep -InEi "$pattern" "$repo_root/$path" || true)
done < <(git -C "$repo_root" ls-files -z)

if [ "$hits" -gt 0 ]; then
  echo "$script_name: $hits hit(s). Say what the thing is: a reviewer, a check, a guard, a record." >&2
  exit 1
fi
echo "no retired word left in tracked files"

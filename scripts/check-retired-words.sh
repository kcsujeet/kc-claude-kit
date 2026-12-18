#!/usr/bin/env bash
# Fails when a retired word (a name the kit dropped) is left in a tracked file or file name. One entry per word
# in the list at the bottom: its pattern (whole word, case-insensitive), the names it may keep, where it is read,
# and an optional allow file.
#
#   banned word   the kit's old name for a review topic's checkpoint: read in every tracked file and file name,
#                 as a part of a name joined by a hyphen, underscore, dot or slash too (kc-<word>s, <word>_report).
#   walk          the kit's old name for the QA job: read under plugins/. A use that is not the QA job, or an
#                 older name a reader still accepts, is a row of retired-walk-allowed.tsv: a path pattern
#                 and a line pattern (both ERE, the line pattern case-insensitive), separated by a tab. The three
#                 kept script and receipt names (check-walk-receipt, guard-review-walk, walk-receipt) are not hits.
#
# CHANGELOG.md files keep their history and docs/restructure-plan.md is the plan that retired the first word;
# neither is read.
#
# Usage: check-retired-words.sh [<repo root>]
#   Reads the files git tracks in <repo root> (default: the current directory), skipping binary files.
#   Prints one line per hit as <file>:<line>: <text> and exits 1 when there is any, 0 when none, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
script_dir=$(cd "$(dirname "$0")" && pwd)
[ "$#" -le 1 ] || { echo "usage: $script_name [<repo root>]" >&2; exit 2; }
repo_root=${1:-.}
git -C "$repo_root" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "$script_name: $repo_root is not a git work tree" >&2; exit 2; }

readonly HIT_TEXT_WIDTH=160 # one hit stays one readable log line
hits=0
hints=""

# check_word <pattern> <names kept (ERE, or none)> <read only under this path prefix, or none> <allow file, or none> <hint>
check_word() {
  local pattern=$1 kept=$2 scope=$3 allow_file=$4 hint=$5 before=$hits path found
  [ "$kept" != none ] || kept='@@none@@'
  while IFS= read -r -d '' path; do
    case "$path" in
      CHANGELOG.md | */CHANGELOG.md | docs/restructure-plan.md) continue ;;
    esac
    [ "$scope" = none ] || case "$path" in "$scope"*) ;; *) continue ;; esac
    if printf '%s' "$path" | tr '[:upper:]' '[:lower:]' | sed -E "s/$kept//g" | grep -Eq "$pattern"; then
      echo "$path: the file name holds the banned word"
      hits=$((hits + 1))
    fi
    [ -f "$repo_root/$path" ] || continue
    grep -Iq . "$repo_root/$path" 2>/dev/null || continue
    found=$(awk -v pattern="$pattern" -v kept="$kept" -v file="$path" -v allow="$allow_file" -v width="$HIT_TEXT_WIDTH" '
      BEGIN {
        if (allow != "none") {
          while ((getline row < allow) > 0) {
            if (row == "" || row ~ /^#/) continue
            split(row, column, "\t")
            if (file ~ ("^(" column[1] ")")) allowed[++allowed_count] = tolower(column[2])
          }
        }
      }
      {
        line = tolower($0); gsub(kept, "", line)
        if (line !~ pattern) next
        for (i = 1; i <= allowed_count; i++) if (line ~ allowed[i]) next
        printf "%s:%d: %s\n", file, FNR, substr($0, 1, width)
      }' "$repo_root/$path")
    if [ -n "$found" ]; then
      printf '%s\n' "$found"
      hits=$((hits + $(printf '%s\n' "$found" | grep -c .)))
    fi
  done < <(git -C "$repo_root" ls-files -z)
  [ "$hits" -eq "$before" ] || hints="$hints$hint"$'\n'
}

# The banned word is built from two halves so this file does not hold it.
banned="ga""te"
check_word "(^|[^a-z])(${banned}(s|d)?|ga""ting)([^a-z]|\$)" none none none \
  "Say what the thing is: a topic, a reviewer, a check, a guard, a record."
check_word '(^|[^a-z0-9_])walk(s|ed|ing)?([^a-z0-9_]|$)' 'check-walk-receipt|guard-review-walk|walk-receipt' plugins/ "$script_dir/retired-walk-allowed.tsv" \
  "The QA job is called QA: say QA, test or check. A use that is not the QA job, or an older name a reader accepts, is a row of scripts/retired-walk-allowed.tsv."

if [ "$hits" -gt 0 ]; then
  echo "$script_name: $hits hit(s)." >&2
  printf '%s' "$hints" >&2
  exit 1
fi
echo "no retired word left in tracked files"

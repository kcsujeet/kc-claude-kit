#!/usr/bin/env bash
# react §R10: a component file that calls `useEffect` and never returns markup, only `null`: a
# component that exists for its side effect, which belongs in a hook the page calls.
# Each hit is a line for the topic to judge, not a finding.
#
# Usage: effect-only-component.sh <diff-file|-> [repo-root]
# Reads each changed .tsx/.jsx file whole from repo-root (default: the current directory) and
# reports its `return null` lines when one of them is an added line. A file with any JSX return
# (`return <`, `return (` then `<`, or `=> <`) is left out.
# Prints `path:line: text` per hit. Exits 0 with or without hits, 2 on a usage error.
# Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
diff_copy="$work_dir/review.diff"
cat "$1" > "$diff_copy"
kc_added_lines "$diff_copy" | cut -f1,2 > "$work_dir/added.tsv"

kc_changed_files "$diff_copy" | while IFS= read -r changed_path; do
  case "$changed_path" in *.tsx | *.jsx) ;; *) continue ;; esac
  [ -f "$repo_root/$changed_path" ] || continue
  awk -v path="$changed_path" '
    FNR == NR { added[$1 SUBSEP $2] = 1; next }
    /(^|[^A-Za-z0-9_$])useEffect[[:space:]]*\(/ { has_effect = 1 }
    /return[[:space:]]*<|=>[[:space:]]*\(?[[:space:]]*<[A-Za-z>]/ { has_markup = 1 }
    awaiting_markup && /^[[:space:]]*<[A-Za-z>]/ { has_markup = 1 }
    { awaiting_markup = ($0 ~ /return[[:space:]]*\([[:space:]]*$/) }
    /return[[:space:]]+null[[:space:]]*;?[[:space:]]*$/ { null_line[++null_count] = FNR; null_text[null_count] = $0 }
    END {
      if (!has_effect || has_markup) exit
      touched = 0
      for (i = 1; i <= null_count; i++) if ((path SUBSEP null_line[i]) in added) touched = 1
      if (!touched) exit
      for (i = 1; i <= null_count; i++) printf "%s:%d: %s\n", path, null_line[i], null_text[i]
    }
  ' FS='\t' "$work_dir/added.tsv" FS='\n' "$repo_root/$changed_path"
done

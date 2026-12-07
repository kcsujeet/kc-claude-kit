#!/usr/bin/env bash
# kaizen §KZ6: an existing unit the change touches that grows its surface: a member added to an
# existing props or options type, or a parameter added to an existing function. A unit that grows for
# one caller's case is reshaped instead (the caller passes an override, or the state moves to its
# owner); each hit gets a verdict: the unit's own job, or reshape it. New files are left out.
#
# Usage: unit-surface-growth.sh <diff-file|-> [repo-root]
# Reads each changed file whole from repo-root (default: the current directory) to find the type an
# added member belongs to. Prints `path:line: text` per hit, the added line in the new file.
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/kit-path.sh
. "$script_dir/../../../scripts/lib/kit-path.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-handbook)/scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
diff_copy="$work_dir/review.diff"
cat "$1" > "$diff_copy"
kc_added_files "$diff_copy" > "$work_dir/new-files.txt"

# A member added to an existing type whose name ends in Props or Options (TypeScript, JavaScript).
kc_added_lines "$diff_copy" | while IFS=$'\t' read -r changed_path line_number text; do
  case "$changed_path" in *.ts | *.tsx | *.js | *.jsx | *.vue | *.svelte) ;; *) continue ;; esac
  if grep -qxF -- "$changed_path" "$work_dir/new-files.txt"; then continue; fi
  printf '%s' "$text" | grep -Eq '^[[:space:]]+[A-Za-z_$][A-Za-z0-9_$]*\??:[[:space:]]' || continue
  [ -f "$repo_root/$changed_path" ] || continue
  # The nearest declaration above the line, unless a closing brace at column 0 ends a block first.
  owner=$(awk -v stop="$line_number" '
    NR >= stop { exit }
    /^}/ { owner = "" }
    /^(export[[:space:]]+)?(interface|type)[[:space:]]+[A-Za-z0-9_]+/ { owner = $0 }
    END { print owner }' "$repo_root/$changed_path")
  printf '%s' "$owner" | grep -Eq '(interface|type)[[:space:]]+[A-Za-z0-9_]*(Props|Options)([[:space:]<={]|$)' || continue
  printf '%s:%s: %s\n' "$changed_path" "$line_number" "$text"
done

# A parameter added to an existing function: a def or function line removed and added back, in one
# file, with more parameters (Ruby, Python, JavaScript, TypeScript).
awk -v new_files="$work_dir/new-files.txt" '
  function get_name(text,    rest) {
    rest = text
    sub(/^[[:space:]]*(export[[:space:]]+)?(async[[:space:]]+)?(def|function)[[:space:]]+/, "", rest)
    sub(/[^A-Za-z0-9_?!.].*$/, "", rest)
    return rest
  }
  function count_params(text,    inside, open_at, close_at, count) {
    open_at = index(text, "("); if (!open_at) return 0
    inside = substr(text, open_at + 1); close_at = index(inside, ")")
    if (close_at) inside = substr(inside, 1, close_at - 1)
    if (inside ~ /^[[:space:]]*$/) return 0
    count = gsub(/,/, ",", inside)
    return count + 1
  }
  function is_definition(text) {
    return text ~ /^[[:space:]]*(export[[:space:]]+)?(async[[:space:]]+)?(def|function)[[:space:]]+[A-Za-z_]/
  }
  BEGIN { while ((getline name < new_files) > 0) is_new[name] = 1 }
  /^\+\+\+ / {
    path = substr($0, 5); sub(/^b\//, "", path)
    split("", removed)
    next
  }
  /^--- / { next }
  /^@@ / {
    header = $0; sub(/^@@ -[^ ]* \+/, "", header); sub(/[, ].*$/, "", header)
    new_line = header + 0; next
  }
  /^-/ {
    text = substr($0, 2)
    if (is_definition(text)) removed[get_name(text)] = count_params(text)
    next
  }
  /^\+/ {
    text = substr($0, 2); line_number = new_line; new_line++
    if ((path in is_new) || !is_definition(text)) next
    name = get_name(text)
    if ((name in removed) && count_params(text) > removed[name]) printf "%s:%d: %s\n", path, line_number, text
    next
  }
  /^ / { new_line++ }
' "$diff_copy"

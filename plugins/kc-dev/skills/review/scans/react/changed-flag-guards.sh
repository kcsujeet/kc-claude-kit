#!/usr/bin/env bash
# A form field's own "changed" flag (`getFieldState('total').isDirty`, `dirtyFields.total`) read in a file that also
# fills fields in by code (`setValue`, `resetField`). The flag compares with the starting value, so it also turns on
# for a value the code filled in, and a check meaning "the person typed this" then holds for one nobody typed.
# The whole form's `isDirty` is left out: it answers "is there anything to save?".
# Each hit is a line for the reviewer to judge, not a finding.
#
# Usage: changed-flag-guards.sh <diff-file|-> [repo-root]
# Prints `path:line: text` per line, old ones too: the change around an old check is often what makes it wrong. Each
# changed file is read from repo-root (default: the current directory); one that is not there, or a test, is left
# out. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"
kc_require_diff_arg "$(basename "$0")" "${1:-}" " [repo-root]"
repo_root=${2:-.}

field_flag='getFieldState[(]|fieldState[?]?[.](isDirty|isTouched)|(dirty|touched)Fields([?][.]|[.]|\[)|[}][[:space:]]*=[^=].*(dirty|touched)Fields|get[(](dirty|touched)Fields'
kc_changed_files "$1" | while IFS= read -r changed_path; do
  file=$repo_root/$changed_path
  [[ "$changed_path" =~ \.[cm]?[jt]sx?$ ]] && [[ ! "$changed_path" =~ $KC_TEST_PATHS ]] && [ -f "$file" ] || continue
  grep -qE '(^|[^A-Za-z0-9_$])(setValue|resetField)[[:space:]]*\(' "$file" || continue
  FIELD_FLAG=$field_flag awk -v path="$changed_path" '$0 ~ ENVIRON["FIELD_FLAG"] && !/^[[:space:]]*(\/\/|[*])/ && !/getFieldState[(][^)]*[)][.](error|invalid)/ { print path ":" FNR ": " $0 }' "$file"
done

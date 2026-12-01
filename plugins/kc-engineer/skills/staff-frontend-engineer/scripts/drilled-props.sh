#!/usr/bin/env bash
# staff frontend §FE3: a prop handed on unchanged (name={name}, :name="name") in two or more changed
# component files: a value drilled through components that only pass it along. The state may belong
# with the component that owns its readers, or the shared component may take an override instead.
# Each hit is a pass-through line for the reviewer to judge, not a finding.
#
# Usage: drilled-props.sh <diff-file|->
# Reads the added lines of .tsx, .jsx, .vue and .svelte files outside test paths. Prints
# `path:line: text` per pass-through line, for each name passed through in two or more files.
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/kit-path.sh
. "$script_dir/../../../scripts/lib/kit-path.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-handbook)/scripts/lib/diff-lines.sh"

[ "$#" -eq 1 ] || kc_require_diff_arg "$(basename "$0")" ""
kc_require_diff_arg "$(basename "$0")" "$1"

kc_added_lines "$1" | KC_TESTS="$KC_TEST_PATHS" awk -F '\t' '
  function record(name,    key) {
    key = name SUBSEP $1
    if (!(key in seen_in_file)) { seen_in_file[key] = 1; file_count[name]++ }
    hit_count++; hit_name[hit_count] = name; hit_text[hit_count] = $1 ":" $2 ": " $3
  }
  $1 !~ /\.(tsx|jsx|vue|svelte)$/ || $1 ~ ENVIRON["KC_TESTS"] { next }
  {
    text = $3; rest = text
    # JSX and Svelte: name={name}
    while (match(rest, /[A-Za-z_][A-Za-z0-9_]*=\{[A-Za-z_][A-Za-z0-9_]*\}/)) {
      pair = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
      name = pair; sub(/=.*/, "", name)
      value = pair; sub(/^[^{]*\{/, "", value); sub(/\}$/, "", value)
      if (name == value) record(name)
    }
    rest = text
    # Vue: :name="name"
    while (match(rest, /:[A-Za-z_][A-Za-z0-9_-]*="[A-Za-z_][A-Za-z0-9_]*"/)) {
      pair = substr(rest, RSTART + 1, RLENGTH - 1); rest = substr(rest, RSTART + RLENGTH)
      name = pair; sub(/=.*/, "", name)
      value = pair; sub(/^[^"]*"/, "", value); sub(/"$/, "", value)
      if (name == value) record(name)
    }
  }
  END { for (i = 1; i <= hit_count; i++) if (file_count[hit_name[i]] >= 2 && !printed[hit_text[i]]++) print hit_text[i] }
'

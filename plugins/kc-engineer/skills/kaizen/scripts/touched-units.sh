#!/usr/bin/env bash
# kaizen §KZ8: every unit the change touches, so each gets a verdict, not only the ones whose own file
# grew. Prints, sorted and unique, one per line: each changed non-test source file, and each repo file
# an added line of one of them imports (a relative import, or an alias import such as '@/x', '~/x' or
# '#x', resolved to the existing file when it can; otherwise the import spec as written). A new caller
# that leans on a messy existing helper lists the helper even though its file is not in the diff.
#
# Usage: touched-units.sh <diff-file|-> [repo-root]
# repo-root is the current directory by default. Exits 0 with or without output, 2 on a usage error.
# Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/kit-path.sh
. "$script_dir/../../../scripts/lib/kit-path.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-handbook)/scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=$(cd "${2:-.}" && pwd -P)
work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
diff_copy="$work_dir/review.diff"
cat "$1" > "$diff_copy"

is_source() { printf '%s' "$1" | grep -Eq "$KC_CODE_PATHS" && ! printf '%s' "$1" | grep -Eq "$KC_TEST_PATHS"; }

# Prints the existing repo file a path (no extension needed) names, relative to the root.
existing_file() {
  local base=$1 suffix
  for suffix in "" .ts .tsx .js .jsx .mjs .cjs .vue .svelte .rb .py /index.ts /index.tsx /index.js /index.jsx; do
    if [ -f "$base$suffix" ]; then
      printf '%s\n' "$(cd "$(dirname "$base$suffix")" && pwd -P)/$(basename "$base$suffix")" | sed "s|^$repo_root/||"
      return 0
    fi
  done
  return 1
}

resolve_spec() {
  local from_dir=$1 spec=$2 rest dir candidate
  case "$spec" in
    ./* | ../*)
      dir="$repo_root/$from_dir/$(dirname "$spec")"
      if [ -d "$dir" ] && existing_file "$dir/$(basename "$spec")"; then return 0; fi
      ;;
    @/* | ~/* | '#'*)
      rest=${spec#@/}; rest=${rest#\~/}; rest=${rest#\#}; rest=${rest#/}
      dir="$repo_root/$from_dir"
      while :; do
        for candidate in "$dir/$rest" "$dir/src/$rest"; do
          if [ -d "$(dirname "$candidate")" ] && existing_file "$candidate"; then return 0; fi
        done
        if [ "$dir" = "$repo_root" ]; then break; fi
        dir=$(dirname "$dir")
      done
      ;;
  esac
  printf '%s\n' "$spec"
}

{
  kc_changed_files "$diff_copy" | while IFS= read -r changed_path; do
    if is_source "$changed_path"; then printf '%s\n' "$changed_path"; fi
  done
  kc_added_lines "$diff_copy" | while IFS=$'\t' read -r changed_path _ text; do
    is_source "$changed_path" || continue
    { printf '%s\n' "$text" | grep -oE "(from|import|require|require_relative)[[:space:]]*\(?[[:space:]]*['\"][^'\"]+['\"]" || true; } | sed -E "s/^[^'\"]*['\"]//; s/['\"]$//" | while IFS= read -r spec; do
      case "$spec" in ./* | ../* | @/* | ~/* | '#'*) ;; *) continue ;; esac
      resolve_spec "$(dirname "$changed_path")" "$spec"
    done
  done
} | sort -u

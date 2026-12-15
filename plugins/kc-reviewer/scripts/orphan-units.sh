#!/usr/bin/env bash
# kc-reviewer:skeptic: modules the change leaves with no importer. For each import line the diff removes, finds the
# module it named; when no file other than the module itself and tests still imports it, the module is an
# orphan, a unit the skeptic must answer: delete it, or say who still needs it. A module that never had an
# importer in this diff is not listed, and entry points a framework loads by path (pages, routes, layouts) are exempt.
#
# Prints, sorted and unique, one "orphan <path>" per module. Language-blind: an import is a removed line holding
# import, from, require or require_relative and a quoted module path (or a Python "from a.b import").
#
# Usage: orphan-units.sh <diff-file|-> [repo-root]
# repo-root is the current directory by default. Exits 0 with or without output, 2 on a usage error.
# Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$script_dir/lib/kit-path.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-handbook)/scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=$(cd "${2:-.}" && pwd -P)
work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
diff_copy="$work_dir/review.diff"
cat "$1" > "$diff_copy"

readonly ENTRY_PATHS='(^|/)(pages|routes|bin|config)/|(^|/)(page|layout|route|loading|error|main|index|application)\.[A-Za-z]+$'
readonly TEST_FILE_PATHS="$KC_TEST_PATHS"

# Prints <importing path><TAB><module spec> for each import line the diff removes.
list_removed_imports() {
  awk -v squote="'" '
    /^diff --git / { in_hunk = 0; next }
    !in_hunk && /^--- / { old_path = substr($0, 5); sub(/\t.*$/, "", old_path); sub(/^a\//, "", old_path); next }
    !in_hunk && /^\+\+\+ / { next }
    /^@@ / { in_hunk = 1; next }
    in_hunk && substr($0, 1, 1) == "-" {
      text = substr($0, 2)
      if (text !~ /(^|[^A-Za-z0-9_])(import|from|require|require_relative|use)([^A-Za-z0-9_]|$)/) next
      spec = ""
      if (match(text, "[\"" squote "][^\"" squote "]+[\"" squote "]")) { spec = substr(text, RSTART + 1, RLENGTH - 2) }
      else if (match(text, /^[ \t]*from[ \t]+[A-Za-z_.][A-Za-z0-9_.]*[ \t]+import/)) { spec = text; sub(/^[ \t]*from[ \t]+/, "", spec); sub(/[ \t]+import.*$/, "", spec) }
      else if (match(text, /^[ \t]*import[ \t]+[A-Za-z_][A-Za-z0-9_.]*[ \t]*$/)) { spec = text; sub(/^[ \t]*import[ \t]+/, "", spec); sub(/[ \t]+$/, "", spec) }
      if (spec != "") printf "%s\t%s\n", old_path, spec
    }' "$diff_copy"
}

# Prints the text with each regex metacharacter escaped.
escape_ere() {
  printf '%s' "$1" | awk '{
    out = ""
    for (i = 1; i <= length($0); i++) {
      c = substr($0, i, 1)
      if (index("[]\\.*^$+?(){}|", c) > 0) out = out "\\" c; else out = out c
    }
    print out
  }'
}

# Prints a path with its . and .. segments folded away.
fold_path() {
  printf '%s' "$1" | awk -F/ '{
    n = 0
    for (i = 1; i <= NF; i++) {
      if ($i == "." || $i == "") continue
      if ($i == ".." && n > 0) { n--; continue }
      parts[++n] = $i
    }
    out = parts[1]
    for (i = 2; i <= n; i++) out = out "/" parts[i]
    print out
  }'
}

# Prints the module file (relative to the root) an import spec names, or nothing: relative to the importing
# file, or by its tail anywhere in the repo for an alias or a package path (a Python dotted path too).
find_module() {
  local importer=$1 spec=$2 tail suffix candidate
  case "$spec" in
    ./* | ../*)
      for suffix in "" $KC_MODULE_SUFFIXES; do
        candidate=$(fold_path "$(dirname "$importer")/$spec$suffix")
        if [ -f "$repo_root/$candidate" ]; then printf '%s\n' "$candidate"; return 0; fi
      done
      return 1 ;;
  esac
  tail=$(printf '%s' "$spec" | sed -E 's|^[~@#]/||')
  case "$tail" in */*) ;; *.*) tail=$(printf '%s' "$tail" | tr . /) ;; esac
  tail=$(escape_ere "$tail")
  for suffix in "" $KC_MODULE_SUFFIXES; do
    candidate=$(cd "$repo_root" && git ls-files | grep -E "(^|/)$tail$(escape_ere "$suffix")$" | head -n 1 || true)
    if [ -n "$candidate" ]; then printf '%s\n' "$candidate"; return 0; fi
  done
  return 1
}

# True when a file other than the module and its tests still imports the module.
has_importer() {
  local module=$1 stem escaped
  stem=$(basename "$module"); stem=${stem%%.*}
  case "$module" in */index.*) stem=$(basename "$(dirname "$module")") ;; esac
  escaped=$(escape_ere "$stem")
  (cd "$repo_root" && git grep -l -I -E -e "[/'\"]$escaped(/index)?(\.[A-Za-z]+)?['\"]" -e "(^|[^A-Za-z0-9_])(import|from|require|require_relative|include|use)[^A-Za-z0-9_].*[^A-Za-z0-9_]$escaped([^A-Za-z0-9_]|$)" -- . 2>/dev/null || true) \
    | grep -vxF "$module" | grep -vE "$TEST_FILE_PATHS" | grep -q .
}

list_removed_imports | sort -u | while IFS=$'\t' read -r importer spec; do
  module=$(find_module "$importer" "$spec") || continue
  [ "$module" != "$importer" ] || continue
  if grep -Eq "$ENTRY_PATHS" <<< "$module"; then continue; fi
  if grep -Eq "$TEST_FILE_PATHS" <<< "$module"; then continue; fi
  has_importer "$module" || printf 'orphan %s\n' "$module"
done | sort -u

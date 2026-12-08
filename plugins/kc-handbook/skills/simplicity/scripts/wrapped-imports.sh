#!/usr/bin/env bash
# The reuse search (kc-reviewer skeptic §SK2, run from here): an import the diff adds straight from a library when the repo already reaches that
# name through a module of its own (a shared switch over the UI kit's, an HTTP client instance over the
# bare library, a date helper over the date library), so the new code skips the project's defaults.
# A wrapper is told by how the repo uses it, not by a lint rule: a module that imports the name from the
# library and that other files import, either named for it (`Switch.tsx` for `Switch`: found even when
# many files already import the raw one) or one of the few direct importers (`http.ts` for axios).
#
# Usage: wrapped-imports.sh <diff-file|-> [repo-root]
# Reads the `import ... from '<library>'` statements (one line or spread over lines) of every tracked
# JavaScript or TypeScript file outside tests and stories in repo-root (default: the current directory). A library
# is a bare specifier: not relative, not absolute, not a path alias (`@/`, `~/`, `#`) and not one of the
# repo's own workspace packages (a tracked package.json's `name`); subpaths count as their package
# (`@mui/material/Switch` is `@mui/material`). Type-only imports carry no defaults and are skipped. For
# each name a statement the diff adds imports from a library, finds a file that imports the same name
# from it directly and is imported by at least MIN_USERS other files, and whose module is named for the
# name or is one of at most MAX_DIRECT direct importers. Prints
# `path:line: text [<name> from <library> is reached through <file>]`.
# Built for recall: each hit gets a verdict (use the wrapper, or why the raw import is needed here).
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
# More than MAX_DIRECT direct importers means the repo uses the library as is; fewer than MIN_USERS
# importers of the module means it is a page or a one-off, not the way in.
readonly MAX_DIRECT=2
readonly MIN_USERS=2

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" |
  KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ /\.(js|jsx|ts|tsx|mjs|cjs)$/ && $1 !~ ENVIRON["KC_TEST"] && $1 !~ /\.stories\./ { print $1 "\t" $2 }' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0
git -C "$repo_root" ls-files 2>/dev/null |
  KC_TEST=$KC_TEST_PATHS awk '$0 ~ /\.(js|jsx|ts|tsx|mjs|cjs)$/ && $0 !~ ENVIRON["KC_TEST"] && $0 !~ /\.stories\./' > "$work_dir/files.txt" || true
[ -s "$work_dir/files.txt" ] || exit 0
# The repo's own packages, by the names other packages import them under.
workspace_names=$(cd "$repo_root" && git ls-files -- 'package.json' '*/package.json' 2>/dev/null |
  while IFS= read -r manifest; do sed -nE 's/.*"name"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' "$manifest" | head -n 1; done | tr '\n' ' ')

# One pass over the repo's import statements:
#   I<TAB>file<TAB>first line<TAB>last line<TAB>library<TAB>name   a name imported from a library
#   L<TAB>module name                                 a local import, by the module it names
# One awk over every file (FILENAME, FNR), not one per file: a large repo has thousands.
# A tracked file deleted in the work tree is left out, so awk never stops on a missing file.
# shellcheck disable=SC2016  # the quoted text is an awk program run through xargs, not shell
(cd "$repo_root" && while IFS= read -r file_path; do [ -f "$file_path" ] && printf '%s\0' "$file_path"; done < "$work_dir/files.txt" | xargs -0 awk -v workspace_names="$workspace_names" '
    function trim(text) { gsub(/^[ \t]+|[ \t]+$/, "", text); return text }
    # The module a local specifier names: its last segment without extension, or the folder of an index.
    function get_module(specifier) {
      sub(/\.(js|jsx|ts|tsx|mjs|cjs)$/, "", specifier)
      sub(/\/index$/, "", specifier)
      sub(/.*\//, "", specifier)
      return specifier
    }
    BEGIN { split(workspace_names, workspace_list, " "); for (i in workspace_list) is_workspace[workspace_list[i]] = 1 }
    # The package a bare specifier names: `@scope/name` or `name`, without its subpath.
    function get_package(specifier, parts) {
      split(specifier, parts, "/")
      return specifier ~ /^@/ ? parts[1] "/" parts[2] : parts[1]
    }
    function is_library(specifier) { return specifier !~ /^(\.|\/|@\/|~\/|#)/ && !(get_package(specifier) in is_workspace) }
    function emit_statement(statement, start, end, specifier, clause, default_name, named_list, named_count, named_index, name) {
      if (!match(statement, /from[ \t]*["\047][^"\047]+["\047]/)) return
      specifier = substr(statement, RSTART, RLENGTH)
      sub(/^from[ \t]*["\047]/, "", specifier)
      sub(/["\047]$/, "", specifier)
      if (!is_library(specifier)) { print "L\t" get_module(specifier); return }
      clause = substr(statement, 1, RSTART - 1)
      if (clause ~ /^[ \t]*import[ \t]+type[ \t]/) return
      sub(/^[ \t]*import[ \t]+/, "", clause)
      specifier = get_package(specifier)
      default_name = clause
      sub(/[,{].*$/, "", default_name)
      default_name = trim(default_name)
      if (default_name ~ /^\*/) default_name = "*"
      if (default_name != "") print "I\t" file "\t" start "\t" end "\t" specifier "\t" default_name
      if (match(clause, /\{[^}]*\}/)) {
        named_count = split(substr(clause, RSTART + 1, RLENGTH - 2), named_list, ",")
        for (named_index = 1; named_index <= named_count; named_index++) {
          name = trim(named_list[named_index])
          if (name ~ /^type[ \t]/) continue
          sub(/[ \t]+as[ \t].*$/, "", name)
          if (name != "") print "I\t" file "\t" start "\t" end "\t" specifier "\t" name
        }
      }
    }
    FNR == 1 { file = FILENAME; statement = ""; start = 0 }
    statement == "" && /^[ \t]*import[ \t]/ { statement = ""; start = FNR }
    start == FNR || statement != "" {
      statement = statement " " $0
      if (statement ~ /from[ \t]*["\047][^"\047]+["\047]/ || statement ~ /^[ \t]*import[ \t]+["\047]/) {
        emit_statement(statement, start, FNR)
        statement = ""
      }
    }
  ' 2>/dev/null) > "$work_dir/imports.tsv"

awk -F '\t' -v max_direct="$MAX_DIRECT" -v min_users="$MIN_USERS" '
  FILENAME == ARGV[1] { is_added[$1 "\t" $2] = 1; next }
  FILENAME == ARGV[2] {
    if ($1 == "L") users[$2]++
    else if ($1 == "I") {
      direct[$5 "\t" $6] = direct[$5 "\t" $6] SUBSEP $2
      statements[++statement_count] = $2 "\t" $3 "\t" $4 "\t" $5 "\t" $6
    }
    next
  }
  END {
    for (i = 1; i <= statement_count; i++) {
      split(statements[i], part, "\t")
      file = part[1]; start = part[2]; end = part[3]; library = part[4]; name = part[5]
      # A statement counts as added when the diff adds any of its lines (a name added to a long import).
      is_new = 0
      for (line = start; line <= end; line++) if ((file "\t" line) in is_added) is_new = 1
      if (!is_new) continue
      count = split(substr(direct[library "\t" name], 2), importers, SUBSEP)
      wrapper = ""
      other_count = 0
      for (j = 1; j <= count; j++) {
        if (importers[j] == file) continue
        other_count++
        module = importers[j]
        sub(/\.(js|jsx|ts|tsx|mjs|cjs)$/, "", module)
        sub(/\/index$/, "", module)
        sub(/.*\//, "", module)
        if (users[module] < min_users) continue
        if (module == name) named_wrapper = importers[j]
        else if (few_wrapper == "") few_wrapper = importers[j]
      }
      wrapper = named_wrapper
      if (wrapper == "" && other_count <= max_direct) wrapper = few_wrapper
      named_wrapper = ""
      few_wrapper = ""
      if (wrapper == "") continue
      printf "%s\t%s\t%s from %s is reached through %s\n", file, start, name, library, wrapper
    }
  }
' "$work_dir/added.tsv" "$work_dir/imports.tsv" > "$work_dir/hits.tsv"
[ -s "$work_dir/hits.tsv" ] || exit 0

# Unique per whole hit: two names imported on one line are two hits.
sort -t "$(printf '\t')" -k1,1 -k2,2n -k3 -u "$work_dir/hits.tsv" | while IFS=$'\t' read -r path line note; do
  text=$(sed -n "${line}p" "$repo_root/$path")
  printf '%s:%s: %s [%s]\n' "$path" "$line" "$text" "$note"
done

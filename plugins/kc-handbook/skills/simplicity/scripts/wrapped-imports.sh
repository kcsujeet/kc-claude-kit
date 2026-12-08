#!/usr/bin/env bash
# simplicity §P4: an import the diff adds straight from a library when the repo already reaches that
# name through a module of its own (a shared switch over the UI kit's, an HTTP client instance over the
# bare library, a date helper over the date library), so the new code skips the project's defaults.
# A wrapper is told by how the repo uses it, not by a name or a lint rule: few files import the name
# from the library directly, and one of them is what other files import.
#
# Usage: wrapped-imports.sh <diff-file|-> [repo-root]
# Reads the `import ... from '<library>'` statements (one line or spread over lines) of every tracked
# JavaScript or TypeScript file outside tests in repo-root (default: the current directory). A library
# is a bare specifier: not relative, not absolute and not a path alias (`@/`, `~/`, `#`). For each name
# a statement the diff adds imports from a library, lists the files that import the same name from the
# same library directly when there are at most MAX_DIRECT of them and one is imported by at least
# MIN_USERS other files (a file other files import from exports what they take). Prints `path:line: text [<name> from <library> is reached through <file>]`.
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
  KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ /\.(js|jsx|ts|tsx|mjs|cjs)$/ && $1 !~ ENVIRON["KC_TEST"] { print $1 "\t" $2 }' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0
git -C "$repo_root" ls-files 2>/dev/null |
  KC_TEST=$KC_TEST_PATHS awk '$0 ~ /\.(js|jsx|ts|tsx|mjs|cjs)$/ && $0 !~ ENVIRON["KC_TEST"]' > "$work_dir/files.txt" || true
[ -s "$work_dir/files.txt" ] || exit 0

# One pass over the repo's import statements:
#   I<TAB>file<TAB>first line<TAB>last line<TAB>library<TAB>name   a name imported from a library
#   L<TAB>module name                                 a local import, by the module it names
(cd "$repo_root" && while IFS= read -r file_path; do
  [ -f "$file_path" ] && awk -v file="$file_path" '
    function trim(text) { gsub(/^[ \t]+|[ \t]+$/, "", text); return text }
    # The module a local specifier names: its last segment without extension, or the folder of an index.
    function module_of(specifier) {
      sub(/\.(js|jsx|ts|tsx|mjs|cjs)$/, "", specifier)
      sub(/\/index$/, "", specifier)
      sub(/.*\//, "", specifier)
      return specifier
    }
    function is_library(specifier) { return specifier !~ /^(\.|\/|@\/|~\/|#)/ }
    function emit_statement(statement, start, end, specifier, clause, default_name, named_list, named_count, named_index, name) {
      if (!match(statement, /from[ \t]*["\047][^"\047]+["\047]/)) return
      specifier = substr(statement, RSTART, RLENGTH)
      sub(/^from[ \t]*["\047]/, "", specifier)
      sub(/["\047]$/, "", specifier)
      if (!is_library(specifier)) { print "L\t" module_of(specifier); return }
      clause = substr(statement, 1, RSTART - 1)
      sub(/^[ \t]*import[ \t]+(type[ \t]+)?/, "", clause)
      default_name = clause
      sub(/[,{].*$/, "", default_name)
      default_name = trim(default_name)
      if (default_name ~ /^\*/) default_name = "*"
      if (default_name != "") print "I\t" file "\t" start "\t" end "\t" specifier "\t" default_name
      if (match(clause, /\{[^}]*\}/)) {
        named_count = split(substr(clause, RSTART + 1, RLENGTH - 2), named_list, ",")
        for (named_index = 1; named_index <= named_count; named_index++) {
          name = trim(named_list[named_index])
          sub(/^type[ \t]+/, "", name)
          sub(/[ \t]+as[ \t].*$/, "", name)
          if (name != "") print "I\t" file "\t" start "\t" end "\t" specifier "\t" name
        }
      }
    }
    statement == "" && /^[ \t]*import[ \t]/ { statement = ""; start = FNR }
    start == FNR || statement != "" {
      statement = statement " " $0
      if (statement ~ /from[ \t]*["\047][^"\047]+["\047]/ || statement ~ /^[ \t]*import[ \t]+["\047]/) {
        emit_statement(statement, start, FNR)
        statement = ""
      }
    }
  ' "$file_path"
done < "$work_dir/files.txt") > "$work_dir/imports.tsv"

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
        if (users[module] >= min_users && wrapper == "") wrapper = importers[j]
      }
      if (other_count == 0 || other_count > max_direct || wrapper == "") continue
      printf "%s\t%s\t%s from %s is reached through %s\n", file, start, name, library, wrapper
    }
  }
' "$work_dir/added.tsv" "$work_dir/imports.tsv" > "$work_dir/hits.tsv"
[ -s "$work_dir/hits.tsv" ] || exit 0

sort -t "$(printf '\t')" -k1,1 -k2,2n -u "$work_dir/hits.tsv" | while IFS=$'\t' read -r path line note; do
  text=$(sed -n "${line}p" "$repo_root/$path")
  printf '%s:%s: %s [%s]\n' "$path" "$line" "$text" "$note"
done

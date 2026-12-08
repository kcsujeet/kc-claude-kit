#!/usr/bin/env bash
# The reuse search (kc-reviewer skeptic §SK2, run from here): a type or interface the diff adds whose fields are mostly those of a type the repo
# already has, so the new one may restate it (a form's values that match the record they edit, a
# request body that repeats the resource). Names differ, so a name search misses it; this compares
# field names.
#
# Usage: same-field-types.sh <diff-file|-> [repo-root]
# Reads every tracked TypeScript file outside tests in repo-root (default: the current directory),
# collects each `type X = {` and `interface X {` block with its top-level field names, and for each
# block that starts on a line the diff adds, lists the other blocks holding at least MIN_SHARED of its
# fields and at least SHARED_PERCENT percent of them.
# Prints `path:line: type <Name> shares its fields with <Other> (path:line)[, ...]`, at most
# MAX_PLACES others. Built for recall: each hit gets a verdict (reuse or derive from the existing
# type, or why the new one differs). Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
# Fewer shared fields than MIN_SHARED is a coincidence (id, name); SHARED_PERCENT of the new type's
# fields found in the other makes it a likely restatement; MAX_PLACES keeps a hit short.
readonly MIN_SHARED=3
readonly SHARED_PERCENT=75
readonly MAX_PLACES=3

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" | awk -F '\t' '$1 ~ /\.(ts|tsx|mts|cts)$/ { print $1 ":" $2 }' > "$work_dir/added.txt"
[ -s "$work_dir/added.txt" ] || exit 0
git -C "$repo_root" ls-files 2>/dev/null |
  KC_TEST=$KC_TEST_PATHS awk '$0 ~ /\.(ts|tsx|mts|cts)$/ && $0 !~ ENVIRON["KC_TEST"]' > "$work_dir/files.txt" || true
[ -s "$work_dir/files.txt" ] || exit 0

# One line per block: path:line<TAB>name<TAB>field,field,...
while IFS= read -r file_path; do
  [ -f "$repo_root/$file_path" ] || continue
  awk -v path="$file_path" '
    function count_brace_depth_change(text,   opens, closes, probe) {
      probe = text; opens = gsub(/\{/, "", probe); probe = text; closes = gsub(/\}/, "", probe)
      return opens - closes
    }
    depth == 0 {
      if (match($0, /^[ \t]*(export[ \t]+)?(declare[ \t]+)?(type[ \t]+[A-Za-z_$][A-Za-z0-9_$]*(<[^>]*>)?[ \t]*=[ \t]*\{|interface[ \t]+[A-Za-z_$][A-Za-z0-9_$]*(<[^>]*>)?([ \t]+extends[ \t]+[^{]+)?[ \t]*\{)[ \t]*$/)) {
        name = $0; sub(/^[ \t]*(export[ \t]+)?(declare[ \t]+)?(type|interface)[ \t]+/, "", name); sub(/[^A-Za-z0-9_$].*$/, "", name)
        start = FNR; fields = ""; depth = 1
      }
      next
    }
    {
      if (depth == 1 && match($0, /^[ \t]*(readonly[ \t]+)?["\047]?[A-Za-z_$][A-Za-z0-9_$]*["\047]?[?]?[ \t]*:/)) {
        field = substr($0, 1, RLENGTH); sub(/^[ \t]*(readonly[ \t]+)?["\047]?/, "", field); sub(/["\047]?[?]?[ \t]*:$/, "", field)
        fields = fields (fields == "" ? "" : ",") field
      }
      depth += count_brace_depth_change($0)
      if (depth <= 0) { printf "%s:%d\t%s\t%s\n", path, start, name, fields; depth = 0 }
    }
  ' "$repo_root/$file_path"
done < "$work_dir/files.txt" > "$work_dir/blocks.tsv"

awk -F '\t' -v added_file="$work_dir/added.txt" -v min_shared="$MIN_SHARED" -v shared_percent="$SHARED_PERCENT" -v max_places="$MAX_PLACES" '
  BEGIN { while ((getline line < added_file) > 0) added[line] = 1 }
  { n++; at[n] = $1; name[n] = $2; field_list[n] = $3 }
  END {
    for (i = 1; i <= n; i++) {
      if (!(at[i] in added)) continue
      count = split(field_list[i], mine, ",")
      if (count < min_shared) continue
      found = ""; shown = 0
      for (j = 1; j <= n && shown < max_places; j++) {
        if (j == i || (at[j] in added)) continue
        split("", theirs); split(field_list[j], other_fields, ",")
        for (k in other_fields) theirs[other_fields[k]] = 1
        shared = 0
        for (k = 1; k <= count; k++) if (mine[k] in theirs) shared++
        if (shared < min_shared || shared * 100 < count * shared_percent) continue
        found = found (shown ? ", " : "") name[j] " (" at[j] ")"; shown++
      }
      if (found != "") printf "%s: type %s shares its fields with %s\n", at[i], name[i], found
    }
  }
' "$work_dir/blocks.tsv"

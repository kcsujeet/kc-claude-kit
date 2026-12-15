#!/usr/bin/env bash
# kc-reviewer:skeptic: starting points for "does something in the repo or its libraries already do this job?".
# From the diff it prints, one per line, where to look first; it never limits the search, and the skeptic
# searches with its own judgment too (the block check only requires the question was asked and answered).
#
#   resource <stem>              a name the change is about: a changed file's name or a word of a unit it declares
#   route <path>:<line>: <text>  a route or endpoint line naming that stem (files named routes, router, urls,
#                                endpoints, or under routes/ and config/)
#   similar <path>               a tracked file, outside the diff and not a test, whose name holds the stem
#   library <name>               a dependency of the project (package.json, Gemfile, requirements.txt, go.mod,
#                                Cargo.toml), its main libraries, since one of them may already do the job
#
# Usage: wheel-leads.sh <diff-file|-> [repo-root]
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

readonly MAX_ROUTES_PER_STEM=5
readonly MAX_SIMILAR=15
readonly MAX_LIBRARIES=40
readonly MIN_STEM_LENGTH=4
readonly STOP_WORDS=' get set add new the and for with from into this that make list index show create update delete find fetch build check handle value values data item items test spec helper helpers util utils index main default props type types '
readonly ROUTE_FILES='(^|/)(routes?|router|urls?|endpoints?)[^/]*$|(^|/)(routes|config)/'

# Prints the lower-case words of a name (camelCase, snake_case, kebab-case), one per line.
split_words() {
  printf '%s\n' "$1" | sed -E 's/([a-z0-9])([A-Z])/\1 \2/g; s/([A-Z]+)([A-Z][a-z])/\1 \2/g' | tr '[:upper:]_.-' '[:lower:]   ' | tr ' ' '\n' | grep -E '^[a-z]+$' || true
}

# Prints the stems the diff is about: words of changed file names and of declared unit names, singular, length >= 4.
list_stems() {
  {
    kc_added_files "$diff_copy"
    grep -E '^\+\+\+ b/' "$diff_copy" | sed 's|^+++ b/||'
  } | sort -u | grep -vE "$KC_TEST_PATHS" | while IFS= read -r changed_path; do
    base=$(basename "$changed_path"); base=${base%%.*}
    split_words "$base"
  done
  bash "$script_dir/skeptic-units.sh" list "$diff_copy" "$repo_root" 2>/dev/null | awk '$1 == "new" && $2 != "file" { print $4 }' | while IFS= read -r unit_name; do
    split_words "$unit_name"
  done
}

stems=$(list_stems | awk -v min="$MIN_STEM_LENGTH" -v stop="$STOP_WORDS" '
  { word = $0; if (length(word) > 3 && word ~ /s$/ && word !~ /ss$/) word = substr(word, 1, length(word) - 1) }
  length(word) >= min && index(stop, " " word " ") == 0 && !seen[word]++ { print word }')

changed_files="$work_dir/changed.txt"
grep -E '^\+\+\+ b/' "$diff_copy" | sed 's|^+++ b/||' | sort -u > "$changed_files"

for stem in $stems; do
  printf 'resource %s\n' "$stem"
done

for stem in $stems; do
  (cd "$repo_root" && git ls-files | grep -E "$ROUTE_FILES" | while IFS= read -r route_file; do
    git grep -n -I -i -F -e "$stem" -- "$route_file" 2>/dev/null | sed -E 's/^([^:]+:[0-9]+):/\1: /' || true
  done) | head -n "$MAX_ROUTES_PER_STEM" | sed 's/^/route /'
done

for stem in $stems; do
  (cd "$repo_root" && git ls-files) | grep -viE "$KC_TEST_PATHS|node_modules|(package-lock|yarn\.lock|pnpm-lock)" | awk -v stem="$stem" 'BEGIN { IGNORECASE = 1 } { base = tolower($0); sub(/^.*\//, "", base); if (index(base, stem) > 0) print }' | grep -vxF -f "$changed_files" || true
done | sort -u | head -n "$MAX_SIMILAR" | sed 's/^/similar /'

list_libraries() {
  cd "$repo_root"
  git ls-files | grep -E '(^|/)(package\.json|Gemfile|requirements[^/]*\.txt|go\.mod|Cargo\.toml)$' | while IFS= read -r manifest; do
    case "$manifest" in
      *package.json) awk '/"(dependencies|devDependencies|peerDependencies)"[ \t]*:/ { in_deps = 1; next } in_deps && /}/ { in_deps = 0 } in_deps && match($0, /"[^"]+"[ \t]*:/) { name = substr($0, RSTART + 1, RLENGTH - 1); sub(/".*$/, "", name); print name }' "$manifest" ;;
      *Gemfile) sed -nE "s/^[ \t]*gem[ \t]+['\"]([^'\"]+)['\"].*/\1/p" "$manifest" ;;
      *requirements*.txt) sed -nE 's/^([A-Za-z0-9_.-]+).*/\1/p' "$manifest" ;;
      *go.mod) sed -nE 's/^[ \t]*(require[ \t]+)?([a-z0-9.-]+\.[a-z]+\/[^ \t]+)[ \t]+v[0-9].*/\2/p' "$manifest" ;;
      *Cargo.toml) awk '/^\[(dev-)?dependencies\]/ { in_deps = 1; next } /^\[/ { in_deps = 0 } in_deps && /^[A-Za-z0-9_-]+[ \t]*=/ { name = $0; sub(/[ \t]*=.*$/, "", name); print name }' "$manifest" ;;
    esac
  done
}
list_libraries | sort -u | head -n "$MAX_LIBRARIES" | sed 's/^/library /'

#!/usr/bin/env bash
# structure §S24: a default export in a changed file. New code uses named exports; a default export is
# renamed on import, breaks "find all references" and invites a re-export barrel. Each hit is a verdict: make
# it a named export, or say what requires the default.
#
# Usage: default-exports.sh <diff-file|-> [repo-root]
# Lists (1) every default export on a line the diff adds and (2) every default export that already sits in a
# file the diff touches (read from repo-root, default the current directory), so an old default in a file being
# edited is asked about too. A default export is "export default ...", "export { x as default }" and
# "export { default } from ...". Files a framework loads by name (page, layout, route, loading, error,
# not-found, template, middleware, config files, stories, a pages/ folder) and declaration files are left out:
# they need the default.
# Prints "path:line: text" per hit, sorted, and nothing else. Exits 0 with or without hits, 2 on a usage
# error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}

readonly SOURCE_PATHS='\.(js|jsx|ts|tsx|mjs|cjs)$'
readonly FRAMEWORK_PATHS='(^|/)(page|layout|route|loading|error|global-error|not-found|template|default|middleware|instrumentation|sitemap|robots|manifest|opengraph-image|twitter-image|icon|apple-icon|_app|_document|_error)\.[A-Za-z]+$|\.(config|stories|d)\.[A-Za-z]+$|\.d\.ts$|(^|/)pages/'
readonly DEFAULT_EXPORT='^[[:space:]]*export[[:space:]]+default([^A-Za-z0-9_$]|$)|^[[:space:]]*export[[:space:]]*\{[^}]*(^|[^A-Za-z0-9_$])default([^A-Za-z0-9_$]|$)'

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"

{
  kc_sweep "$work_dir/review.diff" "$DEFAULT_EXPORT" "" "$SOURCE_PATHS" | KC_SKIP="$FRAMEWORK_PATHS" awk -F: '$1 !~ ENVIRON["KC_SKIP"]' || true
  kc_changed_files "$work_dir/review.diff" | grep -E "$SOURCE_PATHS" | grep -vE "$FRAMEWORK_PATHS" |
    while IFS= read -r path; do
      [ -f "$repo_root/$path" ] || continue
      grep -nE -- "$DEFAULT_EXPORT" "$repo_root/$path" 2>/dev/null | sed -E "s|^([0-9]+):|$path:\1: |" || true
    done || true
} | LC_ALL=C sort -t: -k1,1 -k2,2n -u | awk -F: '!seen[$1 ":" $2]++'

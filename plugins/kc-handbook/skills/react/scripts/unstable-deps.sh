#!/usr/bin/env bash
# react §R40: a hook dependency that is a new value every render: a name declared in the same
# component as an array or object literal, a `.map`/`.filter`/`.slice`/`.concat` result, or an inline
# function, not wrapped in useMemo or useCallback. The effect or memo then runs every render. A
# compiler that memoizes at build time hides it in the app; a test runner that skips that compiler
# shows it (an update loop), and so does any build without it. Correctness must not rest on a
# transform one environment runs and another skips.
#
# Usage: unstable-deps.sh <diff-file|-> [repo-root]
# For each .ts/.tsx/.js/.jsx file outside tests the diff changes, reads it whole from repo-root
# (default: the current directory). A hook call's dependency array (useEffect, useLayoutEffect,
# useMemo, useCallback, useImperativeHandle) is checked when the array line or the named declaration
# is an added line; the array must sit on one line, the closing `}, [a, b])` form included.
# Prints `path:line: text [<name> is a new value every render]` per dependency, the array's line.
# Built for recall: each hit gets a verdict (memoize or move the value, or why it is stable).
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" |
  KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ /\.(ts|tsx|js|jsx)$/ && $1 !~ ENVIRON["KC_TEST"] { print $1 "\t" $2 }' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0

cut -f1 "$work_dir/added.tsv" | sort -u | while IFS= read -r path; do
  [ -f "$repo_root/$path" ] || continue
  awk -F '\t' -v path="$path" '$1 == path { print $2 }' "$work_dir/added.tsv" > "$work_dir/lines.txt"
  awk -v path="$path" -v lines="$work_dir/lines.txt" '
    BEGIN { while ((getline l < lines) > 0) added[l] = 1 }
    # A declaration inside a function body (indented) whose value is new on every call.
    match($0, /^[ \t]+(const|let)[ \t]+[A-Za-z_$][A-Za-z0-9_$]*[ \t]*(:[^=]+)?=[ \t]*/) {
      name = $0; sub(/^[ \t]+(const|let)[ \t]+/, "", name); sub(/[^A-Za-z0-9_$].*$/, "", name)
      value = substr($0, RLENGTH + 1)
      is_memoized = value ~ /^(React\.)?use(Memo|Callback|Ref|State)/
      is_literal_function_or_new = value ~ /^(\[|\{|(async[ \t]+)?\([^)]*\)[^=]*=>|(async[ \t]+)?[A-Za-z_$][A-Za-z0-9_$]*[ \t]*=>|(async[ \t]+)?function[ \t(]|new[ \t])/
      is_array_copy = value ~ /\.(map|filter|slice|concat|flatMap|reduce)\(/
      is_object_copy = value ~ /^Object\.(keys|values|entries|assign)\(/
      if (!is_memoized && (is_literal_function_or_new || is_array_copy || is_object_copy)) { fresh[name] = 1; fresh_line[name] = FNR }
      else delete fresh[name]
    }
    # A hook call opens; its dependency array closes it, on this line or on a later line that starts
    # by closing the callback (`}, [a])`, `), [a])`). A call in the body (`setList([a])`) is not it.
    # A one-line call with no array (`useEffect(run)`) closes here.
    /use(Effect|LayoutEffect|Memo|Callback|ImperativeHandle)\(/ {
      closes_without_deps = $0 ~ /\)[ \t;]*$/ && $0 !~ /\][ \t]*\)[ \t;]*$/
      in_hook = !closes_without_deps
      hook_line = FNR
    }
    { is_callback_close = FNR == hook_line || /^[ \t]*[\})]/ }
    in_hook && is_callback_close && /\[[^\]]*\][ \t]*\)[ \t;]*$/ {
      deps = $0; sub(/^.*\[/, "", deps); sub(/\].*$/, "", deps)
      n = split(deps, parts, ",")
      for (i = 1; i <= n; i++) {
        d = parts[i]; gsub(/[ \t]/, "", d)
        if (d in fresh && ((FNR in added) || (fresh_line[d] in added))) {
          printf "%s:%d: %s [%s is a new value every render]\n", path, FNR, $0, d
        }
      }
      in_hook = 0
      next
    }
    # A hook spread over lines that closed with no dependency array: `})` or `)` alone.
    in_hook && /^[ \t]*\}?[ \t]*\)[ \t;]*$/ { in_hook = 0 }
  ' "$repo_root/$path"
done

#!/usr/bin/env bash
# simplicity §P2: an optional prop, option or field the diff declares that nothing in the repo passes
# (a component's `size?` no caller sets, a helper's `retries?` no call gives, a hook's `enabled?`
# nobody turns off). It was added for a caller that does not exist yet.
#
# Usage: unused-options.sh <diff-file|-> [repo-root]
# Looks at the lines the diff adds in TypeScript and JavaScript files outside tests for an optional
# member, `name?: Type`, and searches the repo's tracked code files outside tests (repo-root, default
# the current directory) for a place that passes it: `name=` (a JSX attribute) or `name:` that is not
# itself an optional declaration (an object key). A spread (`{...props}`) is not followed, so a hit
# passed only through a spread is a false hit to dismiss.
# Prints `path:line: text [nothing passes <name>]` per hit. Built for recall: each hit gets a verdict
# (drop the option, or name the caller that passes it). Exits 0 with or without hits, 2 on a usage
# error.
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
  KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ /\.(ts|tsx|mts|cts|js|jsx)$/ && $1 !~ ENVIRON["KC_TEST"]' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0
git -C "$repo_root" ls-files 2>/dev/null |
  KC_CODE=$KC_CODE_PATHS KC_TEST=$KC_TEST_PATHS awk '$0 ~ ENVIRON["KC_CODE"] && $0 !~ ENVIRON["KC_TEST"]' > "$work_dir/files.txt" || true

while IFS=$'\t' read -r path line text; do
  case "$text" in *'?:'*) ;; *) continue ;; esac
  name=$(printf '%s\n' "$text" | sed -nE 's/^[[:space:]]*(readonly[[:space:]]+)?([A-Za-z_$][A-Za-z0-9_$]*)\?:.*$/\2/p')
  [ -n "$name" ] || continue
  passed=0
  if [ -s "$work_dir/files.txt" ]; then
    passed=$(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" |
      xargs -0 grep -nE "(^|[^A-Za-z0-9_\$.])${name}(=|[[:space:]]*:)" 2>/dev/null |
      grep -vE "(^|[^A-Za-z0-9_\$])${name}\?[[:space:]]*:" | grep -cv "^${path}:${line}:" || true)
  fi
  [ "${passed:-0}" -gt 0 ] || printf '%s:%s: %s [nothing passes %s]\n' "$path" "$line" "$text" "$name"
done < "$work_dir/added.tsv"

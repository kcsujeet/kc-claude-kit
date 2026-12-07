#!/usr/bin/env bash
# simplicity §P2: an optional prop, option or field the diff declares that nothing in the repo passes
# (a component's `size?` no caller sets, a helper's `retries?` no call gives, a hook's `enabled?`
# nobody turns off). It was added for a caller that does not exist yet.
#
# Usage: unused-options.sh <diff-file|-> [repo-root]
# Looks at the lines the diff adds in TypeScript and JavaScript files outside tests for an optional
# member, `name?: Type`, and searches the repo's tracked code files outside tests (repo-root, default
# the current directory) for a place that passes it:
#   - a member of a `<Component>Props` type: an opening `<Component` tag that sets `name=` or names it
#     bare (`<Component name />`). Other components' props of the same name do not count. A tag that
#     spreads props in (`{...rest}`) may carry it: the hit says how many do, for the reviewer to follow.
#   - any other member: `name=` or `name:` anywhere that is not itself an optional declaration.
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

# The type a line of a file belongs to: the nearest `type X =` or `interface X` above it.
get_owner_type() {
  awk -v stop="$2" 'NR > stop { exit }
    match($0, /^[[:space:]]*(export[[:space:]]+)?(type|interface)[[:space:]]+[A-Za-z_$][A-Za-z0-9_$]*/) {
      found = substr($0, RSTART, RLENGTH); sub(/^.*[[:space:]]/, "", found)
    }
    END { print found }' "$1"
}

# The opening `<component` tags: prints how many there are, how many set name (attribute or bare
# name) and how many spread props in, tab-separated.
count_tags_passing() {
  # shellcheck disable=SC2016 # $ in the awk program is awk's, not the shell's
  tr '\n' '\0' < "$work_dir/files.txt" | (cd "$repo_root" && xargs -0 awk -v component="$1" -v name="$2" '
    FNR == 1 { inside = 0 }
    {
      text = $0
      if (!inside) {
        at = index(text, "<" component)
        if (at == 0) next
        after = substr(text, at + length(component) + 1, 1)
        if (after != "" && after !~ /[[:space:]\/>]/) next
        inside = 1; tag = ""; text = substr(text, at + length(component) + 1)
      }
      tag = tag " " text
      if (text ~ /\/?>/ || text ~ /^[[:space:]]*>/) {
        inside = 0; tags++
        if (tag ~ ("(^|[^A-Za-z0-9_$.])" name "([[:space:]]*=|[[:space:]]|\\/|>|$)")) passing++
        else if (tag ~ /\{[[:space:]]*\.\.\./) spreading++
      }
    }
    END { printf "%d\t%d\t%d\n", tags, passing, spreading }' 2>/dev/null) || printf '0\t0\t0\n'
}

while IFS=$'\t' read -r path line text; do
  case "$text" in *'?:'*) ;; *) continue ;; esac
  option_name=$(printf '%s\n' "$text" | sed -nE 's/^[[:space:]]*(readonly[[:space:]]+)?([A-Za-z_$][A-Za-z0-9_$]*)\?:.*$/\2/p')
  [ -n "$option_name" ] || continue
  [ -s "$work_dir/files.txt" ] || { printf '%s:%s: %s [nothing passes %s]\n' "$path" "$line" "$text" "$option_name"; continue; }
  owner=""
  [ -f "$repo_root/$path" ] && owner=$(get_owner_type "$repo_root/$path" "$line")
  case "$owner" in
    ?*Props)
      component=${owner%Props}
      tag_counts=$(count_tags_passing "$component" "$option_name")
      IFS=$'\t' read -r tags passing spreading <<< "$tag_counts"
      if [ "$tags" -gt 0 ]; then
        spread_note=""
        [ "$spreading" -eq 0 ] || spread_note=", $spreading spread props in"
        [ "$passing" -gt 0 ] || printf '%s:%s: %s [no <%s> passes %s%s]\n' "$path" "$line" "$text" "$component" "$option_name" "$spread_note"
        continue
      fi
      ;;
  esac
  other_use_count=$(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" |
    xargs -0 grep -nE "(^|[^A-Za-z0-9_\$.])${option_name}(=|[[:space:]]*:)" 2>/dev/null |
    grep -vE "(^|[^A-Za-z0-9_\$])${option_name}\?[[:space:]]*:" | grep -cv "^${path}:${line}:" || true)
  [ "${other_use_count:-0}" -gt 0 ] || printf '%s:%s: %s [nothing passes %s]\n' "$path" "$line" "$text" "$option_name"
done < "$work_dir/added.tsv"

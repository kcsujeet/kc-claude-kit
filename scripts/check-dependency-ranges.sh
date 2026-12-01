#!/usr/bin/env bash
# Fails when a plugin's dependency range is not met by the version that plugin has in this repo, so a
# major bump can't ship while another plugin still asks for the old major: an install would refuse to
# load both. Ranges are npm-style carets (^X.Y.Z): the same major (the same minor when the major is 0)
# and at least that version. A dependency with no version, or on another marketplace, is skipped.
#
# Usage: check-dependency-ranges.sh [<repo root>]
#   Prints one line per unmet range and exits 1 when there is any, 0 when all are met, 2 on a usage
#   error or a missing jq.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -le 1 ] || { echo "usage: $script_name [<repo root>]" >&2; exit 2; }
repo_root=${1:-.}
command -v jq > /dev/null || { echo "$script_name: needs jq" >&2; exit 2; }
[ -d "$repo_root/plugins" ] || { echo "$script_name: $repo_root has no plugins folder" >&2; exit 2; }

# True when version $1 meets the caret range $2.
meets_caret() {
  local version=$1 range=${2#^} have_major have_minor have_patch want_major want_minor want_patch
  IFS=. read -r have_major have_minor have_patch <<< "$version"
  IFS=. read -r want_major want_minor want_patch <<< "$range"
  [ "$have_major" -eq "$want_major" ] || return 1
  if [ "$want_major" -eq 0 ]; then [ "$have_minor" -eq "$want_minor" ] || return 1; fi
  [ "$have_minor" -gt "$want_minor" ] && return 0
  [ "$have_minor" -eq "$want_minor" ] && [ "$have_patch" -ge "$want_patch" ]
}

problems=0
for manifest in "$repo_root"/plugins/*/.claude-plugin/plugin.json; do
  plugin=$(jq -r '.name' "$manifest")
  while IFS=$'\t' read -r dependency range; do
    [ -n "$range" ] || continue
    dependency_manifest="$repo_root/plugins/$dependency/.claude-plugin/plugin.json"
    [ -f "$dependency_manifest" ] || continue
    version=$(jq -r '.version' "$dependency_manifest")
    case "$range" in
      ^*) meets_caret "$version" "$range" && continue ;;
      *) [ "$version" = "$range" ] && continue ;;
    esac
    echo "$plugin requires $dependency $range, but $dependency is $version here: raise the range with the bump, or an install refuses to load both"
    problems=$((problems + 1))
  done < <(jq -r '(.dependencies // [])[] | select(type == "object") | select((.marketplace // "") == "") | [.name, (.version // "")] | @tsv' "$manifest")
done
[ "$problems" -eq 0 ]

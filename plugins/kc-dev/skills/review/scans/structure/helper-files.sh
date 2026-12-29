#!/usr/bin/env bash
# Where helpers, types and constants live: with their only user, or grouped by subject in the nearest folder that holds
# all their users. Four signs of the opposite, in the TypeScript and JavaScript files of a diff. Each hit is a verdict:
# move or group it, or say why it is right.
#   holds only <name>        a new file with a single helper, type or constant: a hundred helpers become a hundred files
#   catch-all file name      a new helpers, misc, common or shared file: nobody knows what belongs in it
#   reaches sideways         an added import of another unit's own file (OrderForm.utils beside OrderForm) from outside
#                            that unit: lift what both use to a folder above them
#   all its users are in     a new grouped file kept away from the one folder that holds everything importing it
#
# Usage: helper-files.sh <diff-file|-> [repo-root]
# Files are read from repo-root (default the current directory). Prints `path:line: text` per hit, sorted.
# "holds only" leaves out index files, hooks, a default export, a class, a re-export, and a grouped file
# (`<subject>.utils.ts`, `.types`, `.constants` and the like), which may start with one. Tests, stories, config and
# declaration files are left out everywhere. An import is followed when it is relative or starts with `@/` or `~/` (src).
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}

readonly SOURCE='\.(ts|tsx|js|jsx|mjs|cjs)$'
readonly NOT_SOURCE='\.(config|stories|d)\.[a-z]+$'
readonly NOT_A_HELPER='(^|/)(index|use[A-Z-][^/]*)\.[a-z]+$|\.[jt]sx$'
readonly CATCH_ALL='[Hh]elpers?\.[a-z]+$|(^|/)(misc|common|shared)\.[a-z]+$'
readonly GROUPED='\.(utils|types|constants|styles|schema)$'

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"

is_source() { [[ "$1" =~ $SOURCE && ! "$1" =~ $NOT_SOURCE && ! "$1" =~ $KC_TEST_PATHS ]]; }
is_inside() { [[ "$1/" == "$2/"* || "$2" = . ]]; } # <folder> <folder that may hold it>

# find_package <folder>: the nearest folder above with a package.json, or nothing.
find_package() {
  local folder=$1
  until [ -f "$repo_root/$folder/package.json" ]; do
    [ "$folder" != . ] || return 0
    folder=$(dirname "$folder")
  done
  echo "$folder"
}

# resolve_import <importer> <specifier>: the path it names, without its ending. Nothing for a package.
resolve_import() {
  local folder=$2
  case "$2" in
    ./* | ../*) folder=$(dirname "$1")/$2 ;;
    @/* | [~]/*) [[ "$1" == */src/* ]] && folder=${1%%/src/*}/src/${2#*/} || folder=src/${2#*/} ;;
    *) return 0 ;;
  esac
  awk -v path="$folder" 'BEGIN {
    count = split(path, parts, "/")
    for (i = 1; i <= count; i++) {
      if (parts[i] == "" || parts[i] == ".") continue
      if (parts[i] == "..") depth--; else kept[++depth] = parts[i]
    }
    for (i = 1; i <= depth; i++) printf "%s%s", (i > 1 ? "/" : ""), kept[i]
  }'
}

# get_owner <folder/Name.utils>: the unit the file belongs to, when a file of that name is beside it. A folder of that
# name does not count: `orders/orders.utils.ts` is grouped by subject, for everyone.
get_owner() {
  local folder name ending
  folder=$(dirname "$1")
  name=$(basename "$1")
  name=${name%%.*}
  for ending in ts tsx js jsx; do
    [ ! -f "$repo_root/$folder/$name.$ending" ] || { echo "$name"; return; }
  done
}

check_new_file() {
  local path=$1 stem folder users shared
  stem=$(basename "$path")
  stem=${stem%.*}
  folder=$(dirname "$path")
  if [[ ! "$path" =~ $NOT_A_HELPER ]]; then
    if [[ "$path" =~ $CATCH_ALL ]]; then
      echo "$path:1: catch-all file name"
    elif [[ "$stem" != *.* ]]; then
      awk -v path="$path" '
        /^export[ \t]+(default|\*|\{|class|abstract|=)/ || /^module\.exports/ { is_other = 1 }
        /^export[ \t]+(declare[ \t]+)?(async[ \t]+)?(const|let|function|type|interface|enum)[ \t*]/ {
          name = $0
          sub(/^export[ \t]+(declare[ \t]+)?(async[ \t]+)?(const[ \t]+enum|const|let|function|type|interface|enum)[ \t*]+/, "", name)
          sub(/[^A-Za-z0-9_$].*$/, "", name)
          if (!(name in seen)) { seen[name] = 1; count++; only = name }
        }
        END { if (count == 1 && !is_other) printf "%s:1: holds only %s\n", path, only }
      ' "$repo_root/$path"
    fi
  fi
  [[ "$stem" =~ $GROUPED && -z "$(get_owner "$folder/$stem")" ]] || return 0
  # Every file that imports a module of this name; one more user than there really is only makes a hit less likely.
  users=$(git -C "$repo_root" grep --untracked -lE "['\"/]${stem//./\\.}['\"]" -- '*.ts' '*.tsx' '*.js' '*.jsx' 2> /dev/null |
    while IFS= read -r user; do if [ "$user" != "$path" ] && is_source "$user"; then dirname "$user"; fi; done)
  [ -n "$users" ] || return 0
  shared=$(sort -u <<< "$users" | awk -F/ 'NR == 1 { count = split($0, kept, "/"); next }
    { for (i = 1; i <= count; i++) if ($i != kept[i]) { count = i - 1; break } }
    END { for (i = 1; i <= count; i++) printf "%s%s", (i > 1 ? "/" : ""), kept[i] }')
  shared=${shared:-.}
  if ! is_inside "$folder" "$shared" && [ "$(find_package "$folder")" = "$(find_package "$shared")" ]; then
    echo "$path:1: all its users are in $shared"
  fi
}

{
  kc_added_files "$work_dir/review.diff" | sort -u | while IFS= read -r path; do
    if is_source "$path" && [ -f "$repo_root/$path" ]; then check_new_file "$path"; fi
  done
  { kc_scan "$work_dir/review.diff" "from[ ]+['\"][^'\"]+\\.(utils|types|constants|styles|schema)['\"]" || true; } |
    while IFS= read -r hit; do
      path=${hit%%:*}
      is_source "$path" || continue
      specifier=$(sed -E "s/.*from[ ]+['\"]([^'\"]+)['\"].*/\\1/" <<< "$hit")
      target=$(resolve_import "$path" "$specifier")
      [ -n "$target" ] || continue
      owner=$(get_owner "$target")
      [ -n "$owner" ] || continue
      importer=$(basename "$path")
      folder=$(dirname "$target")
      [ "${importer%%.*}" != "$owner" ] || continue
      # Below the owner's folder is the owner's own part; so is everything in a folder named after it.
      if is_inside "$(dirname "$path")" "$folder" && { [ "$(dirname "$path")" != "$folder" ] || [ "$(basename "$folder")" = "$owner" ]; }; then continue; fi
      echo "$path:$(cut -d: -f2 <<< "$hit"): reaches sideways into $owner's $(basename "$target")"
    done
} | LC_ALL=C sort -t: -k1,1 -k2,2n -u

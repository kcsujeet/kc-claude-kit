#!/usr/bin/env bash
# Lists the screens a change reaches, with how to open each one and the data that shows it, so the test (Step 5 of
# kc-reviewer:code-review) starts from a list instead of a search, and a recheck after a fix opens only what the fix
# changed. A screen nobody wrote down is named, to be added once found.
#
# Usage: list-screens.sh <select-topics-output> [<uses.txt>] [--repo <repo-root>]
#        list-screens.sh --add <file glob> <screen> <how to open it> <data that shows it> [--repo <repo-root>]
#
#   <select-topics-output>  its `qa-item: <path> surface: browser|mobile|email` lines are read. Pass the output for the
#                           fix's own diff on a recheck: a screen the fix does not reach is then not listed.
#   <uses.txt>              trace-uses.sh's output for the same diff: the screens of the files that use a changed one
#                           are listed too (a shared button is seen on the pages that show it).
#
# The list, tab-separated, one screen per line, `#` for a comment:
#   <file glob>	<screen>	<how to open it>	<data that shows it>
#   src/cart/*	Cart	/cart, signed in	a cart with three items, one out of stock
# is read from <repo>/.claude/qa-screens.tsv (shared, committed) and from <repo>.tsv and <repo>+<any name>.tsv in
# ~/.claude/kc-qa-screens (this machine's, KC_QA_SCREENS_DIR overrides the folder), where <repo> is the remote's name.
# --add writes <repo>.tsv there, never the repo: a line added to the repo after its review would change the content that was reviewed.
#
# Prints `screen: <screen> | open: <how> | data: <data> | for: <file>[, <file>...]` per screen, then `unlisted: <file>` per
# changed file no line covers. Exits 0, or 2 on a usage error or an unreadable file.
set -euo pipefail

script_name=$(basename "$0")
scripts_dir=$(dirname "$0")
# shellcheck source=lib/risk-paths.sh
. "$scripts_dir/lib/risk-paths.sh"
# shellcheck source=lib/consumers.sh
. "$scripts_dir/lib/consumers.sh"

fail() { echo "$script_name: $*" >&2; exit 2; }
usage() { echo "usage: $script_name <select-topics-output> [<uses.txt>] [--repo <dir>] | --add <glob> <screen> <open> <data> [--repo <dir>]" >&2; exit 2; }

is_adding_screen=false repo_root=.
arguments=()
while [ $# -gt 0 ]; do
  case "$1" in
    --add) is_adding_screen=true; shift ;;
    --repo) [ $# -ge 2 ] || usage; repo_root=$2; shift 2 ;;
    *) arguments+=("$1"); shift ;;
  esac
done

# The repo's name: the remote's, so every worktree shares one list; the folder's when there is no remote.
repo_name=$(git -C "$repo_root" remote get-url origin 2>/dev/null || true)
[ -n "$repo_name" ] || repo_name=$(cd "$repo_root" && pwd)
repo_name=$(basename "$repo_name" .git)
screens_dir=${KC_QA_SCREENS_DIR:-$HOME/.claude/kc-qa-screens}

if $is_adding_screen; then
  [ "${#arguments[@]}" -eq 4 ] || usage
  for argument in "${arguments[@]}"; do
    [ -n "$argument" ] || fail "every field needs text"
    case "$argument" in *$'\t'* | *$'\n'*) fail "a field holds no tab or line break" ;; esac
  done
  screen_line=$(printf '%s\t%s\t%s\t%s' "${arguments[@]}")
  mkdir -p "$screens_dir"
  if grep -Fxqs -- "$screen_line" "$screens_dir/$repo_name.tsv"; then echo "already listed"; exit 0; fi
  printf '%s\n' "$screen_line" >> "$screens_dir/$repo_name.tsv"
  echo "added to $screens_dir/$repo_name.tsv"
  exit 0
fi

[ "${#arguments[@]}" -ge 1 ] && [ "${#arguments[@]}" -le 2 ] || usage
select_output=${arguments[0]} uses_file=${arguments[1]:-}
[ -r "$select_output" ] || fail "cannot read $select_output"
[ -z "$uses_file" ] || [ -r "$uses_file" ] || fail "cannot read $uses_file"

screen_lines=""
for screens_file in "$repo_root/.claude/qa-screens.tsv" "$screens_dir/$repo_name.tsv" "$screens_dir/$repo_name+"*.tsv; do
  [ -e "$screens_file" ] || continue
  [ -r "$screens_file" ] || fail "cannot read $screens_file"
  screen_lines+=$(grep -Ev '^[[:space:]]*(#|$)' "$screens_file" || true)$'\n'
done

# Prints the screen lines whose glob covers a file, as <screen> <open> <data>.
find_screens() {
  local glob screen how_to_open data_to_show
  while IFS=$'\t' read -r glob screen how_to_open data_to_show; do
    [ -n "$glob" ] || continue
    # shellcheck disable=SC2254 # the glob is the list's pattern
    case "$1" in $glob) printf '%s\t%s\t%s\n' "$screen" "$how_to_open" "$data_to_show" ;; esac
  done <<< "$screen_lines"
}

found_screens="" unlisted_files=""
while IFS= read -r changed_file; do
  [ -n "$changed_file" ] || continue
  file_screens=$(find_screens "$changed_file")
  if [ -n "$uses_file" ]; then
    while IFS= read -r consumer; do
      file_screens+=$'\n'$(find_screens "$consumer")
    done < <(get_consumers "$changed_file" "$uses_file")
  fi
  file_screens=$(grep -v '^$' <<< "$file_screens" | sort -u || true)
  if [ -z "$file_screens" ]; then unlisted_files+="unlisted: $changed_file"$'\n'; continue; fi
  while IFS= read -r file_screen; do found_screens+="$file_screen"$'\t'"$changed_file"$'\n'; done <<< "$file_screens"
done < <(sed -nE 's/^(qa|walk)-item: (.*) surface: (browser|mobile|email)$/\2/p' "$select_output")

printf '%s' "$found_screens" | awk -F'\t' '
  { key = $1 FS $2 FS $3; if (!(key in files)) order[++count] = key; files[key] = files[key] (files[key] ? ", " : "") $4 }
  END { for (i = 1; i <= count; i++) { split(order[i], part, FS); printf "screen: %s | open: %s | data: %s | for: %s\n", part[1], part[2], (part[3] ? part[3] : "any"), files[order[i]] } }'
printf '%s' "$unlisted_files"
[ -z "$unlisted_files" ] || echo "Add each once found: $script_name --add '<file glob>' '<screen>' '<how to open it>' '<data that shows it>'"

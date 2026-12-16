#!/usr/bin/env bash
# PreToolUse guard for Bash: a push to a public repo names no client term. In a repo whose
# .claude/hand-off-checklist.md front matter says `public: true`, `git push` is denied while the lines the branch
# adds to its base branch name a term of the private terms file (one term per line, blank and # lines ignored,
# matched case-insensitively as whole words): $KC_CLIENT_TERMS, or ~/.claude/kc-client-terms.txt. With no terms
# file nothing is checked. The terms are private, so the block names the file and line of a hit and the term.
#
# Usage: guard-client-terms.sh                         hook mode: the PreToolUse payload on stdin; prints the
#                                                      deny JSON on a blocked push, nothing otherwise
#        guard-client-terms.sh scan <diff file> [--terms <file>]
#                                                      prints one line per added line that names a term, exits
#                                                      1 when there is one (ready-receipt.sh uses it for a
#                                                      public repo's pull request)
#        guard-client-terms.sh branch <repo dir> <commit or tree>
#                                                      the push's own check on that content: prints the hits and
#                                                      exits 1 when there is one (go-ahead.sh, before the commit)
# KC_GUARD_NO_JQ=1 forces the sed fallback for reading the payload (used by the tests).

# shellcheck disable=SC2329 # walk_segments calls check_segment by name
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

# scan_diff <diff file> <terms file>: prints "line N names client term "<term>"" for each added line that names one.
scan_diff() {
  local diff_file=$1 terms_file=$2 added_text added_numbers term hit scratch
  [ -r "$terms_file" ] || return 0
  scratch=$(mktemp -d)
  added_text=$scratch/text
  added_numbers=$scratch/numbers
  awk '/^\+\+\+ / { next } /^\+/ { print substr($0, 2) }' "$diff_file" > "$added_text"
  awk '/^\+\+\+ / { next } /^\+/ { print NR }' "$diff_file" > "$added_numbers"
  while IFS= read -r term || [ -n "$term" ]; do
    term=${term%$'\r'}
    case "$term" in "" | "#"*) continue ;; esac
    while IFS=: read -r hit _; do
      echo "$diff_file: line $(sed -n "${hit}p" "$added_numbers") names client term \"$term\""
    done < <(grep -n -i -w -F -e "$term" "$added_text" || true)
  done < "$terms_file"
  rm -rf "$scratch"
}

# True when the repo's hand-off checklist front matter has `public: true`.
is_public_repo() {
  local checklist="$1/.claude/hand-off-checklist.md"
  [ -f "$checklist" ] || return 1
  awk '
    { is_first_line = (NR == 1); is_fence = ($0 == "---") }
    is_first_line && !is_fence { exit 1 }
    !is_first_line && is_fence { closed = 1; exit }
    /^public:[[:space:]]*true/ { found = 1 }
    END { exit !(closed && found) }' "$checklist"
}

# get_branch_hits <repo dir> <commit or tree>: the private terms named in what that content adds to the default branch,
# one line per hit; nothing for a repo that is not public.
get_branch_hits() {
  local repo_dir=$1 base_ref merge_base diff_file terms_file
  is_public_repo "$repo_dir" || return 0
  terms_file=${KC_CLIENT_TERMS:-$HOME/.claude/kc-client-terms.txt}
  [ -r "$terms_file" ] || return 0
  base_ref=$(get_default_branch_ref "$repo_dir")
  [ -n "$base_ref" ] || return 0
  merge_base=$(git -C "$repo_dir" merge-base "$base_ref" HEAD 2>/dev/null) || return 0
  diff_file=$(mktemp)
  git -C "$repo_dir" diff --no-color --no-ext-diff "$merge_base" "$2" > "$diff_file"
  scan_diff "$diff_file" "$terms_file" | sed "s|^$diff_file: ||"
  rm -f "$diff_file"
}

# Checks one shell segment of the command, run in directory $2.
check_segment() {
  local segment=$1 dir=$2 git_args_text git_words_list=() hits
  git_args_text=$(git_words "$segment")
  [ -n "$git_args_text" ] || return 0
  read -ra git_words_list <<< "$git_args_text"
  parse_git_command "$dir" "${git_words_list[@]}"
  [ "${GIT_ARGS[0]:-}" = push ] || return 0
  hits=$(get_branch_hits "$GIT_DIR" HEAD)
  [ -n "$hits" ] || return 0
  print_pretooluse_deny "Blocked by the kc-process plugin: this repo is public (its hand-off checklist has public: true), and what this branch adds names a private client term. Rewrite it neutrally, then push. Hits (line of the branch's diff): $(printf '%s' "$hits" | tr '\n' ';' | cut -c1-600)"
  return 1
}

main() {
  local input command dir
  input="$(cat)"
  command="$(extract_field "$input" command)"
  [ -n "$command" ] || exit 0
  dir="$(extract_field "$input" cwd)"
  walk_segments "$command" "${dir:-$PWD}" check_segment || true
  exit 0
}

if [ "${1:-}" = scan ]; then
  [ "$#" -ge 2 ] && [ -r "$2" ] || { echo "usage: $(basename "$0") scan <diff file> [--terms <file>]" >&2; exit 2; }
  scan_terms=${KC_CLIENT_TERMS:-$HOME/.claude/kc-client-terms.txt}
  [ "${3:-}" != --terms ] || scan_terms=${4:-}
  scan_hits=$(scan_diff "$2" "$scan_terms")
  [ -z "$scan_hits" ] || { printf '%s\n' "$scan_hits"; exit 1; }
  exit 0
fi
if [ "${1:-}" = branch ]; then
  [ "$#" -eq 3 ] || { echo "usage: $(basename "$0") branch <repo dir> <commit or tree>" >&2; exit 2; }
  branch_hits=$(get_branch_hits "$2" "$3")
  [ -z "$branch_hits" ] || { printf '%s\n' "$branch_hits"; exit 1; }
  exit 0
fi
main

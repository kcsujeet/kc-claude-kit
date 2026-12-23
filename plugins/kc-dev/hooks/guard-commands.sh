#!/usr/bin/env bash
# The kit's three blocks, on a Bash command before it runs. Everything else is left alone.
#   merge   a pull request, without KC_MERGE_APPROVED=1 in front of the command
#   post    on someone else's pull request, without KC_POST_APPROVED=1 in front of the command
#   names   a push, or a pull request's text, that names a private term in a public repo. The terms are one per
#           line in $KC_CLIENT_TERMS or ~/.claude/kc-client-terms.txt; without that file nothing is checked
# The two words in front are Claude saying "the person told me to"; they make it stop and check, and prove nothing.
# They are not a permission prompt, because a yes given in chat has to hold after the person has walked away.
# What a command only mentions (a quoted text, a heredoc) is no command, so it is not blocked.
set -u

command -v jq > /dev/null || exit 0
plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
payload=$(cat)
command_text=$(jq -r '.tool_input.command // empty' <<< "$payload")
# Most commands are none of these, so they leave here.
grep -qE '(^|[^[:alnum:]_-])(gh|git)[[:space:]]' <<< "$command_text" || exit 0
folder=$(jq -r '.cwd // empty' <<< "$payload")
folder=${folder:-$PWD}

deny() {
  jq -n --arg reason "Blocked by kc-dev: $1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

# The simple commands of the command text, one per line: heredoc bodies and quoted texts with a space in them are
# taken out, quotes around a single word are dropped, and it is cut at ; & | newline ( ) and backtick.
list_commands() {
  perl -0777 -pe '
    s/\\\n/ /g;
    s/<<-?\s*(["\x27]?)(\w+)\1([^\n]*)\n.*?^\s*\2\s*$/$3/gms;
    s/\x27([^\x27]*)\x27/my $t = $1; $t =~ m{\s} ? "TEXT" : $t/ge;
    s/"((?:[^"\\]|\\.)*)"/my $t = $1; $t =~ m{\$\(} ? $t : $t =~ m{\s} ? "TEXT" : $t/ge;
    s/[;&|()`]+/\n/g;
  ' <<< "$command_text" | sed -E 's/^[[:space:]{$]+//; s/^(then|do|else|if|time|exec)[[:space:]]+//' | grep -E '.' || true
}

# find_repo_flag <command>: the -R/--repo value, or the repo a REST path names.
find_repo_flag() {
  local repo
  repo=$(sed -nE 's/.*[[:space:]](-R|--repo)[[:space:]=]*([^[:space:]]+).*/\2/p' <<< "$1")
  [ -n "$repo" ] || repo=$(sed -nE 's#.*repos/([^/{[:space:]]+/[^/{[:space:]]+)/(pulls|issues)/.*#\1#p' <<< "$1")
  printf '%s' "$repo"
}

# is_own_pull_request <command>: true when the signed-in user wrote the pull request the command is about.
is_own_pull_request() {
  local number repo author login
  number=$(sed -nE 's#.*/(pulls|issues)/([0-9]+).*#\2#p; s#^gh pr (comment|review) ([^ ]* )*(https://[^ ]*/pull/)?([0-9]+)( .*)?$#\4#p' <<< "$1" | head -n 1)
  repo=$(find_repo_flag "$1")
  [ -n "$repo" ] || repo=$(sed -nE 's#.*https://github.com/([^/ ]+/[^/ ]+)/pull/.*#\1#p' <<< "$1")
  # shellcheck disable=SC2086 # an empty number means the current branch's pull request
  author=$(cd "$folder" && gh pr view $number ${repo:+--repo "$repo"} --json author --jq .author.login 2> /dev/null) || return 1
  login=$(gh api user --jq .login 2> /dev/null) || return 1
  [ -n "$author" ] && [ "$author" = "$login" ]
}

# list_private_terms_in <file>: the private terms the file names, on one line.
terms_file=${KC_CLIENT_TERMS:-$HOME/.claude/kc-client-terms.txt}
list_private_terms_in() {
  local terms
  terms=$(tr -d '\r' < "$terms_file" | grep -vE '^[[:space:]]*(#|$)') || return 0
  grep -oiwF -f <(printf '%s\n' "$terms") "$1" | sort -fu | paste -sd, -
}

# may_be_public [<owner/name>]: true unless GitHub says the repo is private, so a failed lookup is still checked.
may_be_public() {
  local visibility
  [ -n "$1" ] || git -C "$folder" remote get-url origin > /dev/null 2>&1 || return 1
  visibility=$(cd "$folder" && gh repo view ${1:+"$1"} --json visibility --jq .visibility 2> /dev/null)
  case "$visibility" in PRIVATE | INTERNAL) return 1 ;; *) return 0 ;; esac
}

# check_names <what> <file> [<owner/name>]: blocks when the file names a private term and the repo is public.
check_names() {
  local found
  found=$(list_private_terms_in "$2")
  if [ -n "$found" ] && may_be_public "${3:-}"; then
    deny "$1 names a private term, and this repo is public: $found. Write it without the name, then run it again."
  fi
}

# move_to <folder>: the later commands run there, when it exists.
move_to() {
  local target=${1/#\~/$HOME}
  folder=$(cd "$folder" 2> /dev/null && cd "$target" 2> /dev/null && pwd || printf '%s' "$folder")
}

require_merge_yes() {
  case "$1" in *KC_MERGE_APPROVED=1*) return ;; esac
  deny "merging a pull request needs the person's yes. Ask them. Once they said yes in this conversation, run it again with KC_MERGE_APPROVED=1 in front."
}

require_post_yes() {
  case "$1" in *KC_POST_APPROVED=1*) return ;; esac
  is_own_pull_request "$2" ||
    deny "this posts on someone else's pull request. Show the person the text and ask. Once they said yes, run it again with KC_POST_APPROVED=1 in front."
}

# True when a `gh api` call writes: a REST call without a field, an input or a method only reads.
is_api_write() {
  grep -qE ' (-f|-F|--field|--raw-field|--input|(-X|--method)[ =]?(POST|PUT|PATCH))' <<< "$1"
}

check_push() {
  local base
  base=$(bash "$plugin_dir/scripts/default-branch.sh" "$folder") || return 0
  { git -C "$folder" diff --no-color --no-ext-diff "$base...HEAD" 2> /dev/null | grep -E '^\+'
    git -C "$folder" log --format=%B "$base..HEAD" 2> /dev/null; } > "$scratch/text"
  check_names "what this branch adds" "$scratch/text"
}

check_pull_request_text() {
  local body_file
  body_file=$(sed -nE 's/.* (-F|--body-file)[ =]([^ ]+).*/\2/p' <<< "$1")
  { printf '%s\n' "$command_text"
    [ -z "$body_file" ] || (cd "$folder" && cat "$body_file" 2> /dev/null); } > "$scratch/text"
  check_names "this text" "$scratch/text" "$(find_repo_flag "$1")"
}

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
while IFS= read -r one; do
  # The command without the variables set in front of it.
  words=$(sed -E 's/^([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*//; s/[[:space:]]+/ /g; s/ $//' <<< "$one")
  case "$words" in
    "cd "*) move_to "${words#cd }" ;;
    "gh pr merge"*--disable-auto*) ;;
    "gh pr merge"*) require_merge_yes "$one" ;;
    "gh api"*/pulls/*/merge*) ! is_api_write "$words" || require_merge_yes "$one" ;;
    "gh pr comment"* | "gh pr review"*) require_post_yes "$one" "$words" ;;
    "gh api"*/pulls/*/comments* | "gh api"*/pulls/*/reviews* | "gh api"*/issues/*/comments*)
      ! is_api_write "$words" || require_post_yes "$one" "$words" ;;
  esac
  [ -r "$terms_file" ] || continue
  case "$words" in
    "git -C "*" push"*) move_to "$(sed -E 's/^git -C ([^ ]+) .*/\1/' <<< "$words")"; check_push ;;
    "git push"*) check_push ;;
    "gh pr create"* | "gh pr edit"* | "gh pr comment"* | "gh pr review"*) check_pull_request_text "$words" ;;
  esac
done < <(list_commands)
exit 0

#!/usr/bin/env bash
# The kit's four blocks, on a Bash command before it runs. Everything else is left alone.
#   merge   a pull request, without KC_MERGE_APPROVED=1 in front of the command. One that another open pull request is
#           built on lands with it, by gh stack merge; KC_STACK_SPLIT=1 lets it land alone
#   post    on someone else's pull request, without KC_POST_APPROVED=1 in front of the command
#   open    a pull request with a changed code file that has no record of a review or of a try-out
#           (scripts/record-step.sh writes them), without KC_STEPS_SKIPPED="<the person's reason>" in front of the command
#   names   a push, or a text sent to a pull request or an issue, that names a private term in a public repo. The terms
#           are one per line in $KC_CLIENT_TERMS or ~/.claude/kc-client-terms.txt; without that file nothing is checked
# The two words in front are Claude saying "the person told me to"; they make it stop and check, and prove nothing.
# They are not a permission prompt, because a yes given in chat has to hold after the person has left.
# It stops a mistake, not someone hiding a command on purpose: a script file that merges is not read, and a file the
# same command writes is checked only through the words that write it.
set -u

hooks_dir=$(cd "$(dirname "$0")" && pwd)
payload=$(cat)

# warn_unchecked <why>: lets the command run and tells the person that nothing was checked.
warn_unchecked() {
  printf '{"systemMessage": "kc-dev: %s, so merges, posts, new pull requests and private names were not checked on this command."}\n' "$1"
  exit 0
}

if ! command -v jq > /dev/null || ! command -v perl > /dev/null; then
  grep -qE '(gh|git)[[:space:]]' <<< "$payload" || exit 0
  warn_unchecked "jq or perl is not installed"
fi
command_text=$(jq -r '.tool_input.command // empty' <<< "$payload")
# Most commands are none of these, so they leave here.
grep -qE '(^|[^[:alnum:]_-])(gh|git)[[:space:]]' <<< "$command_text" || exit 0
session_folder=$(jq -r '.cwd // empty' <<< "$payload")

deny() {
  jq -n --arg reason "Blocked by kc-dev: $1" \
    '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
  exit 0
}

require_merge_yes() {
  [ "$1" = 1 ] ||
    deny "merging a pull request needs the person's yes. Ask them. Once they said yes in this conversation, run it again with KC_MERGE_APPROVED=1 in front."
  shift
  require_stack_order "$@"
}

# require_stack_order <stack split> <folder> <repo> <target>: pull requests built on each other land as one GitHub stack.
# Merged one by one from the first, each merge changes the base of the next, and GitHub drops the approvals that one has.
# So a pull request whose branch is the base of another open one waits. A target or a lookup that cannot be read lets the
# merge through.
require_stack_order() {
  local split=$1 folder=${2:-$session_folder} repo=$3 target=$4 head waiting
  [ "$split" != 1 ] || return 0
  case "$repo$target" in *'?'* | *'$'* | *'{'*) return 0 ;; esac
  head=$(cd "$folder" && gh pr view ${target:+"$target"} ${repo:+--repo "$repo"} --json headRefName,isCrossRepository \
    --jq 'select(.isCrossRepository | not) | .headRefName' 2> /dev/null) || return 0
  [ -n "$head" ] || return 0
  waiting=$(cd "$folder" && gh pr list ${repo:+--repo "$repo"} --base "$head" --state open --json url --jq '.[].url' 2> /dev/null | paste -sd ' ' -)
  [ -n "$waiting" ] || return 0
  # Everything is built on the default branch, so a release from it is no stack.
  [ "$head" != "$(cd "$folder" && gh repo view ${repo:+"$repo"} --json defaultBranchRef --jq .defaultBranchRef.name 2> /dev/null)" ] || return 0
  deny "another open pull request is built on this one ($waiting), and merging this one alone can cost it its approvals. Merge them as one GitHub stack: gh stack link <first> <second> ... when they are not linked yet, then gh stack merge <last>. Only when the person wants this one to land alone, run it again with KC_STACK_SPLIT=1 in front as well."
}

# may_post_freely <folder> <repo> <pull|issue> <target>: true on the signed-in user's own pull request, and on a plain
# issue. A target that cannot be told, or a failed lookup, is false.
may_post_freely() {
  local folder=$1 repo=$2 kind=$3 target=$4 author login
  [ -n "$folder" ] && [ "$target" != "?" ] || return 1
  if [ "$kind" = issue ]; then
    author=$(cd "$folder" && gh api "repos/${repo:-"{owner}/{repo}"}/issues/$target" \
      --jq 'if .pull_request then .user.login else "plain issue" end' 2> /dev/null) || return 1
    [ "$author" != "plain issue" ] || return 0
  else
    author=$(cd "$folder" && gh pr view ${target:+"$target"} ${repo:+--repo "$repo"} --json author --jq .author.login 2> /dev/null) || return 1
  fi
  login=$(gh api user --jq .login 2> /dev/null) || return 1
  [ -n "$author" ] && [ "$author" = "$login" ]
}

require_post_yes() {
  [ "$1" != 1 ] || return 0
  case "$3$5" in *'?'* | *'$'*)
    deny "cannot tell which pull request this is. Name it by its number or link. Once the person said yes to posting on it, run it again with KC_POST_APPROVED=1 in front." ;;
  esac
  may_post_freely "$2" "$3" "$4" "$5" ||
    deny "this posts on someone else's pull request. Show the person the text and ask. Once they said yes, run it again with KC_POST_APPROVED=1 in front."
}

plugin_root=$(dirname "$hooks_dir")

readonly UNREADABLE="so the review and the try-out cannot be checked. Run gh pr create on its own, from the repo's folder, with --head and --base written out."

# require_folder <folder>: false in a folder that is no repo, which has nothing to check.
require_folder() {
  [ -n "$1" ] || deny "cannot tell which folder this opens a pull request from, $UNREADABLE"
  records=$(bash "$plugin_root/scripts/records-folder.sh" "$1")
}

# list_uncovered <record file> <path>...: the paths no counting record holds. A record counts for a commit this pull
# request adds (one a stacked branch inherits from the branch below is in the base), or, when the branch's reflog has its
# commit, for that branch or for no branch yet: work reviewed on the default branch before the branch was made.
list_uncovered() {
  local record_file=$1
  shift
  [ -r "$record_file" ] || record_file=/dev/null
  KC_PATHS=$(printf '%s\n' "$@") KC_BRANCH=$branch KC_DEFAULT=$default KC_COMMITS=$commits KC_REFLOG=$reflog awk -F '\t' '
    function read_set(text, set, list, count, i) { count = split(text, list, "\n"); for (i = 1; i <= count; i++) set[list[i]] = 1 }
    BEGIN { read_set(ENVIRON["KC_COMMITS"], added); read_set(ENVIRON["KC_REFLOG"], was_here) }
    {
      is_own_name = $2 == ENVIRON["KC_BRANCH"] || $2 == "" || $2 == ENVIRON["KC_DEFAULT"]
      if ($1 in added || ($1 in was_here && is_own_name)) covered[$3] = 1
    }
    END { count = split(ENVIRON["KC_PATHS"], list, "\n"); for (i = 1; i <= count; i++) if (list[i] != "" && !(list[i] in covered)) print list[i] }
  ' "$record_file"
}

# require_steps <skipped> <folder> <repo> <base> <head> <commits first> <switched>: a pull request that changes code needs
# each changed file on record as reviewed and as tried.
require_steps() {
  local skipped=$1 folder=$2 base=$4 head=${5#*:} commits_first=$6 switched=$7
  local records branch current revision to default commits reflog from unreviewed untried uncovered named count missing="" how=""
  [ -z "$skipped" ] || return 0
  require_folder "$folder" || return 0
  [ "$switched" != 1 ] || deny "this command switches branch before it opens the pull request, $UNREADABLE"
  case "$base$head" in *'$'*) deny "cannot read the branch named here, $UNREADABLE" ;; esac
  current=$(git -C "$folder" symbolic-ref --quiet --short HEAD 2> /dev/null)
  branch=${head:-$current}
  revision=HEAD
  if git -C "$folder" rev-parse -q --verify "${head:-HEAD}^{commit}" > /dev/null 2>&1; then revision=${head:-HEAD}
  elif git -C "$folder" rev-parse -q --verify "origin/$head^{commit}" > /dev/null 2>&1; then revision=origin/$head; fi
  # A commit the same command still makes is in the working tree now.
  to=$revision
  [ "$commits_first" != 1 ] || [ "$branch" != "$current" ] || to=
  default=$(cd "$folder" && bash "$plugin_root/scripts/default-branch.sh")
  [ -n "$base" ] || base=$default
  [ -n "$base" ] || return 0
  default=${default#origin/}
  ! git -C "$folder" rev-parse -q --verify "origin/$base^{commit}" > /dev/null 2>&1 || base=origin/$base
  from=$(git -C "$folder" merge-base "$base" "$revision" 2> /dev/null) || return 0
  commits=$(git -C "$folder" rev-list "$base..$revision")
  reflog=$(git -C "$folder" log -g --format=%H "refs/heads/$branch" -- 2> /dev/null)

  local -a changed=() with_deleted=()
  while IFS= read -r path; do changed+=("$path"); done < <(cd "$folder" && bash "$plugin_root/scripts/changed-code-files.sh" "$from" ${to:+"$to"} 2> /dev/null)
  while IFS= read -r path; do with_deleted+=("$path"); done < <(cd "$folder" && bash "$plugin_root/scripts/changed-code-files.sh" --deleted "$from" ${to:+"$to"} 2> /dev/null)
  unreviewed=$(list_uncovered "$records/reviewed" ${with_deleted[@]+"${with_deleted[@]}"})
  untried=$(list_uncovered "$records/tried" ${changed[@]+"${changed[@]}"})
  if [ -n "$unreviewed" ]; then
    missing="no review"
    how=" Review it with kc-dev:review, which ends with check-answers.sh <dir> <report>."
  fi
  if [ -n "$untried" ]; then
    missing="${missing:+$missing and }no try-out"
    how="$how Try it with kc-dev:test: bash \"$plugin_root/skills/test/scripts/list-uses.sh\" --out <file>, answer each row, then bash \"$plugin_root/skills/test/scripts/check-tried.sh\" <file>."
  fi
  [ -n "$missing" ] || return 0
  uncovered=$(printf '%s\n%s\n' "$unreviewed" "$untried" | sed '/^$/d' | sort -u)
  count=$(grep -c '' <<< "$uncovered")
  named=$(head -5 <<< "$uncovered" | paste -sd ' ' -)
  [ "$count" -le 5 ] || named="$named and $((count - 5)) more"
  deny "this change has $missing on record. Not covered: $named.$how Only when the person said to skip it, put KC_STEPS_SKIPPED=\"<their reason>\" in front."
}

# require_stack_steps <skipped> <folder> <repo> <base> <commits first> <switched> [<branch or pull request>...]: each
# branch of a stack with no pull request yet is checked against the branch below it. With no branch named, the stack is
# the one gh stack tracks.
require_stack_steps() {
  local skipped=$1 folder=$2 repo=$3 below=$4 commits_first=$5 switched=$6 stack name head open records
  local one_by_one="open them one by one with gh pr create --base <branch below>."
  shift 6
  [ -z "$skipped" ] || return 0
  require_folder "$folder" || return 0
  [ "$switched" != 1 ] || deny "this command switches branch before it opens the pull requests, $UNREADABLE"
  if [ "$#" -eq 0 ]; then
    stack=$(cd "$folder" && gh stack view --json 2> /dev/null | jq -r '.trunk, (.branches[] | select(.isMerged | not) | .name)' 2> /dev/null)
    [ -n "$stack" ] || deny "cannot read the stack, so its branches cannot be checked; $one_by_one"
    below=$(head -1 <<< "$stack")
    # shellcheck disable=SC2046  # a branch name holds no space
    set -- $(sed 1d <<< "$stack")
  fi
  [ -n "$below" ] || below=$(cd "$folder" && bash "$plugin_root/scripts/default-branch.sh")
  below=${below#origin/}
  for name in "$@"; do
    case "$name" in *'$'*) deny "cannot read the branch named here, so it cannot be checked; $one_by_one" ;; esac
    case "$name" in
      https://*) ;;
      *[!0-9]*) head=$name name= ;;
    esac
    if [ -n "$name" ]; then
      head=$(cd "$folder" && gh pr view "$name" --json headRefName --jq .headRefName 2> /dev/null) && [ -n "$head" ] ||
        deny "cannot read a pull request of this stack, so its branches cannot be checked; $one_by_one"
    fi
    name=$head
    open=$(cd "$folder" && gh pr list ${repo:+--repo "$repo"} --head "$name" --state open --json url --jq '.[].url' 2> /dev/null) ||
      deny "cannot tell whether $name has a pull request; $one_by_one"
    # The stack is pushed from the local branches, so they are the base, not what origin still has.
    [ -n "$open" ] || require_steps "" "$folder" "$repo" "$(local_ref "$folder" "$below")" "$name" "$commits_first" ""
    below=$name
  done
}

# local_ref <folder> <branch>: the branch's full name when it is here, else the name as it is.
local_ref() {
  if git -C "$1" rev-parse -q --verify "refs/heads/$2" > /dev/null 2>&1; then echo "refs/heads/$2"; else echo "$2"; fi
}

terms_file=${KC_CLIENT_TERMS:-$HOME/.claude/kc-client-terms.txt}

# list_private_terms_in <file>: the private terms the file names, on one line.
list_private_terms_in() {
  local terms
  terms=$(tr -d '\r' < "$terms_file" | grep -vE '^[[:space:]]*(#|$)') || return 0
  grep -aoiwF -f <(printf '%s\n' "$terms") "$1" | sort -fu | paste -sd, -
}

# check_private_terms <what> <file> <folder> <repo>: blocks when the file names a private term, unless GitHub says the repo is
# private. A failed lookup is blocked too, and says so. <repo> is owner/name or a remote's address; empty is the folder's own.
check_private_terms() {
  local found visibility reason="this repo is public"
  found=$(list_private_terms_in "$2")
  [ -n "$found" ] || return 0
  visibility=$(cd "${3:-/}" && gh repo view ${4:+"$4"} --json visibility --jq .visibility 2> /dev/null)
  case "$visibility" in PRIVATE | INTERNAL) return 0 ;; esac
  [ -n "$visibility" ] || reason="GitHub could not be asked whether this repo is private (check gh auth status)"
  deny "$1 names a private term, and $reason: $found. Write it without the name, then run it again."
}

# print_new_commits <folder> <remote> <revision>...: the lines and messages of the commits the remote does not have.
print_new_commits() {
  local folder=$1 remote=$2
  shift 2
  git -C "$folder" log -p --cc --no-color --no-ext-diff --format= "$@" --not --remotes="$remote" 2> /dev/null | grep -aE '^ ?\+'
  git -C "$folder" log --format=%B "$@" --not --remotes="$remote" 2> /dev/null
}

# print_uncommitted <folder>: what a commit in this same command could still add.
print_uncommitted() {
  git -C "$1" diff HEAD --no-color --no-ext-diff 2> /dev/null | grep -aE '^\+'
  (cd "$(git -C "$1" rev-parse --show-toplevel)" && git ls-files --others --exclude-standard &&
    git ls-files -z --others --exclude-standard | xargs -0 cat 2> /dev/null)
}

# check_push <folder> <remote> <ref> <words> <commits first>
check_push() {
  local folder=$1 remote=$2 ref=$3 words=$4 commits_first=$5 branch address revisions
  [ -n "$folder" ] ||
    deny "cannot tell which folder this pushes from, so private names are not checked. Run the push as its own command from the repo's folder."
  branch=$(git -C "$folder" symbolic-ref --quiet --short HEAD 2> /dev/null)
  [ -n "$remote" ] ||
    remote=$(git -C "$folder" config "branch.$branch.pushRemote" || git -C "$folder" config remote.pushDefault ||
      git -C "$folder" config "branch.$branch.remote" || echo origin)
  address=$(git -C "$folder" remote get-url --push "$remote" 2> /dev/null) || address=$remote
  # A remote that does not exist, or is a folder on this computer, publishes nothing.
  case "$address" in *:*) ;; *) return ;; esac
  # A branch the same command is still to create is made from what is checked out.
  revisions=(HEAD)
  if [ "$ref" = "*" ]; then revisions=(HEAD --branches)
  elif git -C "$folder" rev-parse -q --verify "${ref:-HEAD}^{commit}" > /dev/null 2>&1; then revisions=("${ref:-HEAD}"); fi
  { printf '%s\n' "$words" "$branch"
    print_new_commits "$folder" "$remote" "${revisions[@]}"
    [ -z "$commits_first" ] || print_uncommitted "$folder"; } > "$scratch/text"
  check_private_terms "what this push adds" "$scratch/text" "$folder" "$address"
}

# check_text <folder> <repo> <words> [<file>...]
check_text() {
  local folder=$1 repo=$2 words=$3 file
  shift 3
  printf '%s\n' "$words" > "$scratch/text"
  for file in "$@"; do
    (cd "${folder:-/}" && cat -- "$file" 2> /dev/null) >> "$scratch/text" ||
      deny "cannot read $file, so private names are not checked. Write the file first, then send it in a command of its own, by its full path."
  done
  check_private_terms "this text" "$scratch/text" "$folder" "$repo"
}

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
perl "$hooks_dir/lib/read-commands.pl" "${session_folder:-$PWD}" <<< "$command_text" > "$scratch/actions" 2> /dev/null ||
  warn_unchecked "the command reader failed"
while IFS= read -r line <&3; do
  # The mark at the end keeps the last field when it is empty.
  IFS=$'\x1f' read -ra fields <<< "$line"$'\x1f.'
  unset 'fields[${#fields[@]}-1]'
  kind=${fields[0]}
  case "$kind" in
    merge) require_merge_yes "${fields[@]:1}" ;;
    post) require_post_yes "${fields[@]:1}" ;;
    open) require_steps "${fields[@]:1}" ;;
    stack) require_stack_steps "${fields[@]:1}" ;;
    text) [ ! -r "$terms_file" ] || check_text "${fields[@]:1}" ;;
    push) [ ! -r "$terms_file" ] || check_push "${fields[@]:1}" ;;
  esac
done 3< "$scratch/actions"
exit 0

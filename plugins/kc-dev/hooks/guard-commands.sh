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
command_text=$(jq -r '.tool_input.command // empty' <<< "$payload") || warn_unchecked "the command could not be read"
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
# So a pull request whose branch is the base of another open one waits, and so does one that cannot be looked up. A
# target the command does not name (`gh stack merge`) passes.
require_stack_order() {
  local split=$1 folder=${2:-$session_folder} repo=$3 target=$4 head waiting default
  local unchecked="cannot check whether another pull request is built on this one. Name it by its number and run the merge on its own. Only when it is in no stack, run it again with KC_STACK_SPLIT=1 in front as well."
  [ "$split" != 1 ] || return 0
  [ "$target" != "?" ] || return 0
  case "$repo$target" in *'$'* | *'{'*) deny "$unchecked" ;; esac
  head=$(cd "$folder" && gh pr view ${target:+"$target"} ${repo:+--repo "$repo"} --json headRefName,isCrossRepository \
    --jq 'select(.isCrossRepository | not) | .headRefName' 2> /dev/null) || deny "$unchecked"
  [ -n "$head" ] || return 0
  waiting=$(cd "$folder" && gh pr list ${repo:+--repo "$repo"} --base "$head" --state open --json url --jq '.[].url' 2> /dev/null) ||
    deny "$unchecked"
  [ -n "$waiting" ] || return 0
  waiting=$(paste -sd ' ' - <<< "$waiting")
  # Everything is built on the default branch, so a release from it is no stack.
  default=$(cd "$folder" && gh repo view ${repo:+"$repo"} --json defaultBranchRef --jq .defaultBranchRef.name 2> /dev/null)
  [ "$head" != "$default" ] || return 0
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
  local why
  [ -n "$1" ] || deny "cannot tell which folder this opens a pull request from, $UNREADABLE"
  records=$(bash "$plugin_root/scripts/records-folder.sh" "$1") && return 0
  why=$(LC_ALL=C git -C "$1" rev-parse --git-dir 2>&1) && deny "cannot find the records of $1, $UNREADABLE"
  case "$why" in *"not a git repository"*) return 1 ;; esac
  deny "git cannot read $1, $UNREADABLE"
}

# print_repo_names: the owner/name of each address or name on stdin. GitHub names ignore case.
print_repo_names() { tr '[:upper:]' '[:lower:]' | sed -E 's#/+$##; s#\.git$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#'; }

# require_same_repo <folder> <repo>: the folder says nothing about a repo that none of its remotes is.
require_same_repo() {
  local wanted remotes
  case "$2" in
    "") return 0 ;;
    *'$'* | *'{'*) deny "cannot read the repo named here, $UNREADABLE" ;;
  esac
  wanted=$(print_repo_names <<< "$2")
  remotes=$(git -C "$1" remote -v) || deny "cannot read the remotes of $1, $UNREADABLE"
  awk '{ print $2 }' <<< "$remotes" | print_repo_names | grep -qxF -- "$wanted" ||
    deny "this opens a pull request in $2, which is no remote of $1, so it cannot be checked from here. Run it from that repo's folder."
}

# list_uncovered <record file> <path file>: the paths no counting record holds. A record counts for a commit this pull
# request adds (one a stacked branch inherits from the branch below is in the base), or, when the branch's reflog has its
# commit, for that branch, a name it had before, or no branch yet: work reviewed before the branch was made. The lists
# come as files, since a large change does not fit in the environment. Fails when a list cannot be read.
list_uncovered() {
  local record_file=$1
  [ -e "$record_file" ] || record_file=/dev/null
  awk -F '\t' -v branch="$branch" -v default_branch="$default" -v has_branch="$has_branch" '
    FILENAME == ARGV[1] { added[$0] = 1; next }
    FILENAME == ARGV[2] { was_here[$0] = 1; next }
    FILENAME == ARGV[3] { old_name[$0] = 1; next }
    FILENAME == "-" {
      is_own_name = $2 == "" || has_branch && ($2 == branch || $2 == default_branch || $2 in old_name)
      if ($1 in added || ($1 in was_here && is_own_name)) covered[$3] = 1
      next
    }
    $0 != "" && !($0 in covered)
  ' "$scratch/added" "$scratch/here" "$scratch/old-names" - "$2" < "$record_file"
}

# read_branch_history <folder> <branch>: writes the commits the branch was at, and the names it had before. With no local
# branch of that name, as on a detached head, the folder's own history stands in.
read_branch_history() {
  local folder=$1 name=$2 ref=HEAD old
  has_branch=
  if [ -n "$name" ] && git -C "$folder" rev-parse -q --verify "refs/heads/$name" > /dev/null 2>&1; then
    ref=refs/heads/$name has_branch=1
  fi
  git -C "$folder" log -g --format=%H "$ref" -- > "$scratch/here" 2> /dev/null || : > "$scratch/here"
  : > "$scratch/old-names"
  [ -n "$has_branch" ] || return 0
  git -C "$folder" log -g --format=%gs "$ref" -- 2> /dev/null |
    sed -nE 's#^Branch: renamed refs/heads/(.*) to refs/heads/.*#\1#p' |
    while IFS= read -r old; do
      git -C "$folder" rev-parse -q --verify "refs/heads/$old" > /dev/null 2>&1 || echo "$old"
    done > "$scratch/old-names"
}

# require_steps <skipped> <folder> <repo> <base> <head> <commits first> <switched> <brought> <written>: a pull request that
# changes code needs each changed file on record as reviewed and as tried.
require_steps() {
  local skipped=$1 folder=$2 repo=$3 base=$4 head=${5#*:} commits_first=$6 switched=$7 brought=$8 written=${9:-}
  local records has_branch branch current revision to default top from unreviewed untried uncovered named count missing="" how=""
  local unlisted="cannot list what this change holds, $UNREADABLE"
  [ -z "$skipped" ] || return 0
  require_folder "$folder" || return 0
  [ "$switched" != 1 ] || deny "this command switches branch before it opens the pull request, $UNREADABLE"
  [ "$brought" != 1 ] || deny "this command brings in commits before it opens the pull request, $UNREADABLE"
  case "$base$head" in *'$'*) deny "cannot read the branch named here, $UNREADABLE" ;; esac
  require_same_repo "$folder" "$repo"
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
  if [ -z "$base" ]; then
    # A repo with no commit has nothing to compare.
    git -C "$folder" rev-parse -q --verify HEAD > /dev/null 2>&1 || return 0
    deny "cannot tell which branch this is compared with, so it cannot be checked. Name it with --base."
  fi
  default=${default#origin/}
  ! git -C "$folder" rev-parse -q --verify "origin/$base^{commit}" > /dev/null 2>&1 || base=origin/$base
  git -C "$folder" rev-parse -q --verify "$base^{commit}" > /dev/null 2>&1 ||
    deny "${base} is not here, so this change cannot be compared with it. Run git fetch, then this again."
  from=$(git -C "$folder" merge-base "$base" "$revision" 2> /dev/null) ||
    deny "cannot find where this leaves $base, so it cannot be checked. Run git fetch, then this again."
  git -C "$folder" rev-list "$base..$revision" > "$scratch/added" || deny "$unlisted"
  read_branch_history "$folder" "$branch"

  (cd "$folder" && bash "$plugin_root/scripts/changed-code-files.sh" "$from" ${to:+"$to"}) > "$scratch/changed" 2> /dev/null ||
    deny "$unlisted"
  (cd "$folder" && bash "$plugin_root/scripts/changed-code-files.sh" --deleted "$from" ${to:+"$to"}) > "$scratch/deleted" 2> /dev/null ||
    deny "$unlisted"
  unreviewed=$(list_uncovered "$records/reviewed" "$scratch/deleted") || deny "$unlisted"
  untried=$(list_uncovered "$records/tried" "$scratch/changed") || deny "$unlisted"
  # What the command writes before its commit has content no record can have seen.
  if [ -n "$written" ] && [ -z "$to" ]; then
    top=$(git -C "$folder" rev-parse --show-toplevel) || deny "$unlisted"
    written=$(tr '\036' '\n' <<< "$written" | awk -v top="$top/" 'index($0, top) == 1 { print substr($0, length(top) + 1) }' |
      (cd "$folder" && bash "$plugin_root/scripts/changed-code-files.sh" --paths)) || deny "$unlisted"
    unreviewed=$(printf '%s\n%s' "$unreviewed" "$written" | sed '/^$/d')
    untried=$(printf '%s\n%s' "$untried" "$written" | sed '/^$/d')
  fi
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

# require_stack_steps <skipped> <folder> <repo> <base> <commits first> <switched> <brought> <written>
# [<branch or pull request>...]: each branch of a stack with no pull request yet is checked against the branch below it.
# With no branch named, the stack is the one gh stack tracks. A first number that is a stack's adds to that stack.
require_stack_steps() {
  local skipped=$1 folder=$2 repo=$3 below=$4 commits_first=$5 switched=$6 brought=$7 written=$8 stack name head open top records
  local one_by_one="open them one by one with gh pr create --base <branch below>."
  shift 8
  [ -z "$skipped" ] || return 0
  require_folder "$folder" || return 0
  [ "$switched" != 1 ] || deny "this command switches branch before it opens the pull requests, $UNREADABLE"
  [ "$brought" != 1 ] || deny "this command brings in commits before it opens the pull requests, $UNREADABLE"
  require_same_repo "$folder" "$repo"
  if [ "$#" -eq 0 ]; then
    stack=$(cd "$folder" && gh stack view --json 2> /dev/null | jq -r '.trunk, (.branches[] | select(.isMerged | not) | .name)' 2> /dev/null)
    [ -n "$stack" ] || deny "cannot read the stack, so its branches cannot be checked; $one_by_one"
    below=$(head -1 <<< "$stack")
    # shellcheck disable=SC2046  # a branch name holds no space
    set -- $(sed 1d <<< "$stack")
  fi
  [ -n "$below" ] || below=$(cd "$folder" && bash "$plugin_root/scripts/default-branch.sh")
  # The bottom branch goes by its plain name, so origin's copy is compared: the local one is often behind.
  below=${below#origin/}
  if [ "$#" -gt 1 ] && [[ "$1" =~ ^[0-9]+$ ]] &&
    ! (cd "$folder" && gh pr view "$1" --json headRefName > /dev/null 2>&1); then
    top=$(cd "$folder" && gh api "repos/${repo:-"{owner}/{repo}"}/stacks" --paginate \
      --jq ".[] | select(.number == $1) | .pull_requests[-1].head.ref" 2> /dev/null)
    if [ -n "$top" ]; then
      shift
      below=$(local_ref "$folder" "$top")
    fi
  fi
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
    [ -n "$open" ] || require_steps "" "$folder" "$repo" "$below" "$name" "$commits_first" "" "" "$written"
    # The stack is pushed from the local branches, so the next one is compared with this one as it is here.
    below=$(local_ref "$folder" "$name")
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
  local found
  found=$(grep -aoiwF -f <(printf '%s\n' "$terms") "$1")
  [ "$?" -le 1 ] || return 1
  [ -z "$found" ] || sort -fu <<< "$found" | paste -sd, -
}

# check_private_terms <what> <file> <folder> <repo>: blocks when the file names a private term, unless GitHub says the repo is
# private. A failed lookup is blocked too, and says so. <repo> is owner/name or a remote's address; empty is the folder's own.
check_private_terms() {
  local found visibility reason="this repo is public"
  found=$(list_private_terms_in "$2") || deny "cannot search $1, so private names are not checked. Check $terms_file."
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
  git -C "$folder" log -p --cc --no-color --no-ext-diff --format= "$@" --not --remotes="$remote" > "$scratch/log" 2> /dev/null ||
    return 1
  grep -aE '^ ?\+' "$scratch/log"
  git -C "$folder" log --format=%B "$@" --not --remotes="$remote" 2> /dev/null
}

# print_uncommitted <folder>: what a commit in this same command could still add.
print_uncommitted() {
  git -C "$1" diff HEAD --no-color --no-ext-diff > "$scratch/diff" 2> /dev/null || return 1
  grep -aE '^\+' "$scratch/diff"
  (cd "$(git -C "$1" rev-parse --show-toplevel)" && git ls-files --others --exclude-standard &&
    git ls-files -z --others --exclude-standard | xargs -0 cat 2> /dev/null)
}

# check_push <folder> <remote> <ref> <words> <commits first>
check_push() {
  local folder=$1 remote=$2 ref=$3 words=$4 commits_first=$5 branch address revisions unread=""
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
    print_new_commits "$folder" "$remote" "${revisions[@]}" || unread=1
    if [ -n "$commits_first" ]; then print_uncommitted "$folder" || unread=1; fi; } > "$scratch/text"
  # A repo with no commit, or a folder that is no repo, pushes nothing.
  [ -z "$unread" ] || ! git -C "$folder" rev-parse -q --verify HEAD > /dev/null 2>&1 ||
    deny "cannot read what this push adds, so private names are not checked. Run the push as its own command."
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

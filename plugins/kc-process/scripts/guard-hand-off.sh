#!/usr/bin/env bash
# PreToolUse guard for Bash: blocks publishing a branch, or handing a PR to
# review, until the head commit has a kc-process:ready-for-human-review receipt (which in turn needs a
# kc-process:self-correct record for the same content, its git tree).
#
# Blocked until the commit has a receipt:
#   - the first push of a branch: a `git push` whose target branch is not on
#     the remote yet (`git ls-remote --exit-code --heads`), for the commit
#     being pushed. Read forms: `git push`, `git push -u origin <branch>`,
#     `git push origin <branch>`, `git push --set-upstream origin HEAD`,
#     `git push origin HEAD:<branch>`; any other form checks HEAD and the
#     current branch. Never blocked: a push to its default branch, `--delete`, tags, `--all`,
#     `--mirror`, `--dry-run`, a push outside a git repo (no commit to check), or one where
#     ls-remote fails (network: allowed, with a note on stderr).
#   - every other push of a branch the remote has (fix rounds, rebases) is blocked until the pushed
#     commit's content (git tree) has a clean kc-process:self-correct record (self-correct-record.sh
#     check <tree> --clean). KC_READY_SKIP=1, or a recorded KC_READY_SKIP=branch, still passes.
#   - `gh pr create`, draft or not: the pass receipt precedes the PR.
#   - a hand-off: `gh pr ready` (not --undo), `gh pr edit` with
#     --add-reviewer, or a `gh api` write to a PR's requested_reviewers.
# A boolean flag counts as gh reads it: bare or set true, the last one
# winning, so `--draft=false` is not a draft. The guard finds the commit
# (gh pr view for an existing PR; for a new one the --head branch on GitHub,
# or HEAD of the directory the command runs in, following any `cd` before it)
# and passes only when ready-receipt.sh has a pass or --after receipt for it or its content
# (one for the checklist alone doesn't count). A command containing the
# literal KC_READY_SKIP=1 passes: the skill adds it only when the user has
# said to skip the pass for that PR. A standing skip ("skip the receipt for these PRs") is given once
# with KC_READY_SKIP=branch: the guard records it for each branch the command pushes or hands over
# (branch-skip.sh) and passes the first push and hand-offs of that branch afterwards with no token.
#
# The change from the default branch to that commit is classed first
# (change-class.sh): prose_small (a few prose lines, nothing else) needs no
# pass receipt, only the checklist below; code_small (small, and no risk: line from
# pass-size.sh, so no sensitive or public path, deletion or migration) needs none either;
# full, and any change with a risk line, is checked as above.
#
# When the repo has .claude/hand-off-checklist.md at that commit, the commit
# also needs checklist verdicts (ready-receipt.sh write <sha> --verdicts
# <graded checklist>) with every box PASS, or N/A with a reason; a missing or
# FAIL box blocks, named one line each. A commit this clone doesn't have, with
# no verdicts recorded, can't be read and is not blocked on its checklist.
#
# `drafts: true` in a hand-off checklist's front matter is no longer needed
# and is ignored: a pass receipt always precedes the PR.
#
# Commands are read word by word, so a PR is named the way gh documents it,
# right after the subcommand (`gh pr edit 12 --add-reviewer ana`); with no
# number there, gh's own default, the current branch's PR, is checked.
#
# The first push of a branch is also blocked, whatever the record and receipt say, when it holds changes and the
# branch has no approved plan (kc-engineer's guard-shape.sh unapproved: no shape and plan with the person's typed
# approval, or no look-back approval): only a script's write can have produced them past the edit guards. The
# files are listed. Judged when the pushed commit is the one checked out; KC_READY_SKIP passes it too.
#
# `gh pr create` is also blocked while an item of the session's queue has no verdict (feedback-queue.sh check),
# whatever the change's size. A push is not held.
#
# Before any such push (a branch the remote has or doesn't), the repo's lint runs on the files the
# push adds (lint-changed-files.sh: `.claude/lint-command`, else `npx biome check` when biome.json
# is at the repo root, else nothing) and a failure blocks the push with the lint output.
#
# Output: the PreToolUse deny JSON on a blocked command, nothing otherwise.
# Always exits 0. Hook schema: https://code.claude.com/docs/en/hooks

# shellcheck disable=SC2329 # walk_segments calls check_hand_off_segment by name, so shellcheck sees nothing below it used
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

readonly SKIP_TOKEN='KC_READY_SKIP=1'
# The user's standing skip for a branch's PRs: recorded on first use (branch-skip.sh), honoured after.
readonly SKIP_BRANCH_TOKEN='KC_READY_SKIP=branch'
STANDING_SKIP=false
readonly WRITE_METHOD='(-X|--method)[[:space:]=]*(POST|PATCH|PUT|DELETE)'
readonly FIELD_FLAG='(^|[[:space:]])(-f|-F|--field|--raw-field|--input)([[:space:]=]|[^[:space:]-]|$)'
readonly REVIEWERS_ENDPOINT='repos/([^/[:space:]]+/[^/[:space:]]+)/pulls/([0-9]+)/requested_reviewers'

has_word() {
  local needle=$1 word
  shift
  for word in "$@"; do
    case "$word" in
      "$needle" | "$needle"=*) return 0 ;;
    esac
  done
  return 1
}

# Succeeds when the last of the given boolean flags in the remaining words
# turns it on: bare, or `=` a value gh's flag parser reads as true.
is_flag_on() {
  local short=$1 long=$2 word on=false
  shift 2
  for word in "$@"; do
    case "$word" in
      "$short" | "$long") on=true ;;
      "$short"=* | "$long"=*)
        case "${word#*=}" in
          1 | t | T | true | TRUE | True) on=true ;;
          *) on=false ;;
        esac
        ;;
    esac
  done
  $on
}

# Prints the value of the first of the given flags (`--flag value` or
# `--flag=value`) in the remaining words.
flag_value() {
  local short=$1 long=$2 word take=false
  shift 2
  for word in "$@"; do
    if $take; then
      printf '%s' "$word"
      return
    fi
    case "$word" in
      "$long"=*) printf '%s' "${word#*=}"; return ;;
      "$short" | "$long") take=true ;;
    esac
  done
}

is_hand_off() {
  local rest=$1 words
  read -ra words <<< "$rest"
  [ "${#words[@]}" -ge 2 ] || return 1
  case "${words[0]} ${words[1]}" in
    "pr ready") ! is_flag_on --undo --undo "${words[@]}" ;;
    "pr create") return 0 ;;
    "pr edit") has_word --add-reviewer "${words[@]}" ;;
    api*)
      printf '%s' "$rest" | grep -Eq "$REVIEWERS_ENDPOINT" || return 1
      printf '%s' "$rest" | grep -Eiq "$WRITE_METHOD" || printf '%s' "$rest" | grep -Eq "$FIELD_FLAG"
      ;;
    *) return 1 ;;
  esac
}

# Prints the branch the hand-off names, or nothing.
resolve_branch() {
  local rest=$1 dir=$2 words repo selector head repo_args=()
  read -ra words <<< "$rest"
  repo=$(flag_value -R --repo "${words[@]}")
  if [ -n "$repo" ]; then repo_args=(--repo "$repo"); fi
  case "${words[0]} ${words[1]}" in
    "pr ready" | "pr edit")
      selector=${words[2]:-}
      case "$selector" in -*) selector="" ;; esac
      (cd "$dir" && gh pr view ${selector:+"$selector"} ${repo_args[@]+"${repo_args[@]}"} --json headRefName --jq .headRefName) 2>/dev/null
      ;;
    "pr create")
      head=$(flag_value -H --head "${words[@]}")
      if [ -z "$head" ]; then git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null; else printf '%s' "${head#*:}"; fi
      ;;
  esac
}

# Prints the head commit of the PR the hand-off names, or nothing.
resolve_head() {
  local rest=$1 dir=$2 words repo selector head repo_args=()
  read -ra words <<< "$rest"
  repo=$(flag_value -R --repo "${words[@]}")
  if [ -n "$repo" ]; then repo_args=(--repo "$repo"); fi
  case "${words[0]} ${words[1]}" in
    "pr ready" | "pr edit")
      selector=${words[2]:-}
      case "$selector" in -*) selector="" ;; esac
      (cd "$dir" && gh pr view ${selector:+"$selector"} ${repo_args[@]+"${repo_args[@]}"} --json headRefOid --jq .headRefOid) 2>/dev/null
      ;;
    "pr create")
      head=$(flag_value -H --head "${words[@]}")
      if [ -z "$head" ]; then
        git -C "$dir" rev-parse HEAD 2>/dev/null
      elif [ -n "$repo" ]; then
        (cd "$dir" && gh api "repos/$repo/commits/$head" --jq .sha) 2>/dev/null
      else
        (cd "$dir" && gh api "repos/{owner}/{repo}/commits/$head" --jq .sha) 2>/dev/null
      fi
      ;;
    api*)
      repo=$(printf '%s' "$rest" | sed -nE "s#.*$REVIEWERS_ENDPOINT.*#\\1#p")
      selector=$(printf '%s' "$rest" | sed -nE "s#.*$REVIEWERS_ENDPOINT.*#\\2#p")
      (cd "$dir" && gh pr view "$selector" --repo "$repo" --json headRefOid --jq .headRefOid) 2>/dev/null
      ;;
  esac
}

# $1 is the reason.
print_deny_reason() {
  local skip_hint=" Only when the user has said in their latest message to skip it for this PR, prefix the command with KC_READY_SKIP=1; when they said to skip it for all of this branch's PRs, use KC_READY_SKIP=branch once (it is recorded and honoured on every later push of the branch). Never add either on your own."
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked by the kc-process plugin: %s%s"}}\n' "$1" "$skip_hint"
}

# What to run next, by what is missing for the content of commit $1 (read in directory $2): the
# kc-process:self-correct record keyed on its tree, or only the receipt.
describe_next_step() {
  local tree=""
  if [ -n "${1:-}" ]; then tree=$(git -C "${2:-.}" rev-parse -q --verify "$1^{tree}" 2>/dev/null) || tree=""; fi
  if [ -n "$tree" ] && ! bash "$scripts_dir/self-correct-record.sh" check "$tree" > /dev/null 2>&1; then
    printf 'Its content (tree %s) has no kc-process:self-correct record: run /kc-process:self-correct on it (on what changed, when it changed since a record), then /kc-process:ready-for-human-review, which writes a receipt for the content the PR will show.' "$tree"
  else
    printf 'Run /kc-process:ready-for-human-review: it confirms the self-correct record matches this content and ends in a receipt for the commit the PR will show.'
  fi
}

# $1 is the reason, $2 the head commit and $3 the directory it is read in, when known.
print_deny() {
  print_deny_reason "$1 $(describe_next_step "${2:-}" "${3:-}")"
}

# Denies when the commit's hand-off checklist has unmet boxes (see the header).
# $1 is the commit, $2 the directory it is read in. Prints the deny JSON and
# returns 1 when it blocks.
check_checklist() {
  local sha=$1 dir=$2 unmet root lines
  root=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || root=""
  if unmet=$(bash "$scripts_dir/ready-receipt.sh" check "$sha" --checklist ${root:+--repo "$root"} 2>/dev/null); then
    return 0
  fi
  lines=$(printf '%s' "$unmet" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), "- " $0 }')
  print_deny_reason "commit $sha has a review receipt but its hand-off checklist is not met:\\n$lines\\nGrade every box PASS, or N/A: reason (copy the box lines, replacing [ ] with [PASS], [FAIL] or [N/A: reason]), fix a FAIL, then record it: bash $scripts_dir/ready-receipt.sh write $sha --verdicts <graded-checklist-file>."
  return 1
}

# Denies a push whose changed files fail the repo's lint (lint-changed-files.sh). The push base is
# the remote's copy of the branch, else the merge-base with the remote's default branch; with
# neither known locally nothing is linted. Prints the deny JSON and returns 1 when it blocks.
check_lint() {
  local dir=$1 remote=$2 dst=$3 default=$4 sha=$5 base="" lint_output escaped
  for ref in "refs/remotes/$remote/$dst" "refs/remotes/$remote/$default"; do
    base=$(git -C "$dir" merge-base "$ref" "$sha" 2>/dev/null) && break
    base=""
  done
  [ -n "$base" ] || return 0
  lint_output=$(bash "$scripts_dir/lint-changed-files.sh" "$dir" "$base" "$sha") && return 0
  escaped=$(printf '%s\n' "$lint_output" | head -n 40 | LC_ALL=C tr -d '\000-\010\013-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/	/ /g' | awk '{ printf "%s%s", (NR > 1 ? "\\n" : ""), $0 }')
  print_deny_reason "the lint fails on the files this push adds (the repo's .claude/lint-command, or biome check). Fix it before pushing:\\n$escaped"
  return 1
}

# Denies a push of commit $1 (read in directory $2) to branch $3 when its content (git tree) has no clean
# kc-process:self-correct record: every push, not only the first, so a fix round is checked as well as the
# first version. Prints the deny JSON and returns 1 when it blocks.
check_self_correct_record() {
  local sha=$1 dir=$2 dst=$3 tree
  tree=$(git -C "$dir" rev-parse -q --verify "$sha^{tree}" 2>/dev/null) || return 0
  bash "$scripts_dir/self-correct-record.sh" check "$tree" --clean > /dev/null 2>&1 && return 0
  print_deny_reason "branch '$dst' is already on the remote, but this push's content (tree $tree) has no clean kc-process:self-correct record: every push needs one, not only the first. Run /kc-process:self-correct on the content (on the delta when it changed since a record) until it is clean."
  return 1
}

# Denies the first push of branch $3 when the commit $1 checked out in directory $2 changes files on a branch with
# no approved plan. Prints the deny JSON and returns 1 when it blocks.
check_plan_approved() {
  local sha=$1 dir=$2 dst=$3 head_sha base_ref base_tree=""
  head_sha=$(git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null) || return 0
  [ "$sha" = "$head_sha" ] || return 0
  base_ref=$(get_default_branch_ref "$dir")
  [ -z "$base_ref" ] || base_tree=$(git -C "$dir" merge-base "$base_ref" "$sha" 2>/dev/null) || base_tree=""
  [ -n "$base_tree" ] || base_tree=$(git -C "$dir" hash-object -t tree /dev/null)
  get_unapproved_files "$dir" "$session_transcript" "$base_tree" "$sha^{tree}" || return 0
  print_deny_reason "this first push holds changes ($unapproved_files) on branch '$dst', whose plan is not approved ($unapproved_reason). The edit guards refuse such edits, so these files came by another route, such as a script. Tell the person how each file changed and why, before going on; then write the shape and plan, propose them and wait for their typed approval. Don't work around this. Any other route is caught."
  return 1
}

# Denies a `git push` that publishes a branch the remote doesn't have yet, from
# a commit with no pass or --after receipt. $1 is the directory, the rest the
# words after `git`. Prints the deny JSON and returns 1 when it blocks.
check_push() {
  local dir=$1 word skip=false remote="" refs=() positional=() spec src dst sha cur default status change_class branch_skipped
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      -C)
        case "${2:-}" in
          "") ;;
          /*) dir=$2 ;;
          *) dir="$dir/$2" ;;
        esac
        shift
        ;;
      -c) shift ;;
      -*) ;;
      *) break ;;
    esac
    shift
  done
  [ "${1:-}" = push ] || return 0
  is_review_skipped_by_plan "$dir" && return 0
  shift
  for word in "$@"; do
    if $skip; then skip=false; continue; fi
    # A redirection (`2>&1`, `>out.txt`, `&>log`, `2>` then its file) is the shell's, not a remote or a branch.
    if [[ $word =~ ^([0-9]*|&)(>>|>|<)(.*)$ ]]; then
      [ -n "${BASH_REMATCH[3]}" ] || skip=true
      continue
    fi
    case "$word" in
      -d | --delete | --tags | --mirror | --all | -n | --dry-run) return 0 ;;
      -o | --push-option | --receive-pack | --exec | --repo) skip=true ;;
      -*) ;;
      *) positional+=("$word") ;;
    esac
  done
  cur=$(git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null) || cur=""
  remote=${positional[0]:-}
  [ -n "$remote" ] || remote=$(get_push_remote "$dir" "$cur")
  refs=("${positional[@]:1}")
  if [ "${#refs[@]}" -eq 0 ]; then
    [ -n "$cur" ] || return 0
    refs=("$cur")
  fi
  default=$(git -C "$dir" symbolic-ref --short -q "refs/remotes/$remote/HEAD" 2>/dev/null) || default=""
  default=${default#"$remote"/}
  for spec in "${refs[@]}"; do
    spec=${spec#+}
    case "$spec" in :*) continue ;; esac
    src=${spec%%:*}
    dst=${spec#*:}
    [ "$dst" = HEAD ] && dst=$cur
    case "$dst" in
      refs/tags/*) continue ;;
      refs/heads/*) dst=${dst#refs/heads/} ;;
    esac
    [ -n "$dst" ] || continue
    if $STANDING_SKIP; then
      bash "$scripts_dir/branch-skip.sh" record "$dst" "$dir" || return 0
      continue
    fi
    if [ -n "$default" ]; then
      [ "$dst" = "$default" ] && continue
    else
      case "$dst" in main | master) continue ;; esac
    fi
    if git -C "$dir" rev-parse -q --verify "refs/tags/$src" >/dev/null 2>&1 \
      && ! git -C "$dir" rev-parse -q --verify "refs/heads/$src" >/dev/null 2>&1; then
      continue
    fi
    sha=$(git -C "$dir" rev-parse -q --verify "$src^{commit}" 2>/dev/null) \
      || sha=$(git -C "$dir" rev-parse -q --verify HEAD 2>/dev/null) || continue
    status=0
    GIT_TERMINAL_PROMPT=0 git -C "$dir" ls-remote --exit-code --heads "$remote" "refs/heads/$dst" >/dev/null 2>&1 || status=$?
    # This command commits before it pushes, so the lint (a lint config), the receipt (a new branch) and
    # the self-correct record (a branch the remote has) below would read the old commit.
    branch_skipped=false
    bash "$scripts_dir/branch-skip.sh" check "$dst" "$dir" 2>/dev/null && branch_skipped=true
    remote_lacks_branch=false
    [ "$status" != 2 ] || remote_lacks_branch=true
    remote_has_unskipped_branch=false
    [ "$status" != 0 ] || $branch_skipped || remote_has_unskipped_branch=true
    has_lint_config=false
    ! $CHAIN_MOVED_HEAD || ! bash "$scripts_dir/lint-changed-files.sh" --configured "$dir" || has_lint_config=true
    if $CHAIN_MOVED_HEAD && { $remote_lacks_branch || $remote_has_unskipped_branch || $has_lint_config; }; then
      print_deny_reason "$MOVED_HEAD_REASON"
      return 1
    fi
    check_lint "$dir" "$remote" "$dst" "${default:-main}" "$sha" || return 1
    ! $branch_skipped || continue
    case "$status" in
      0)
        check_self_correct_record "$sha" "$dir" "$dst" || return 1
        continue
        ;;
      2) ;;
      *)
        echo "kc-process: could not reach remote '$remote' to see whether '$dst' exists; not checking for a review receipt." >&2
        continue
        ;;
    esac
    check_plan_approved "$sha" "$dir" "$dst" || return 1
    change_class=$(read_change_class "$dir" --head "$sha")
    if ! is_small_class "$change_class" && ! (cd "$dir" 2>/dev/null && bash "$scripts_dir/ready-receipt.sh" check "$sha" --pass) >/dev/null 2>&1; then
      print_deny_reason "this is the first push of branch '$dst', and its commit $sha has no kc-process:ready-for-human-review receipt. $(describe_next_step "$sha" "$dir")"
      return 1
    fi
    check_checklist "$sha" "$dir" || return 1
  done
  return 0
}

# is_review_skipped_by_plan <dir>: the person's approved plan for the branch in <dir> skips the review
# pass (process-plan.sh review 0), so its record, receipt, lint and checklist are not asked for.
is_review_skipped_by_plan() {
  local planned_review
  planned_review=$(get_plan_value review "$1" "$session_transcript")
  [ "$planned_review" = 0 ]
}

# check_hand_off_segment <segment> <dir>: checks one shell segment of the command, run in <dir>: a push,
# or a gh command that opens or hands over a PR. Prints the deny JSON and exits on a block.
check_hand_off_segment() {
  local segment=$1 dir=$2 rest words head change_class branch
  note_chain_segment "$segment" "$dir"
  rest=$(git_words "$segment")
  if [ -n "$rest" ]; then
    read -ra words <<< "$rest"
    check_push "$dir" "${words[@]}" || exit 0
    return 0
  fi
  rest=$(gh_words "$segment")
  [ -n "$rest" ] || return 0
  is_hand_off "$rest" || return 0
  if [[ $rest == "pr create"* ]]; then
    local queued
    queued=$(get_queue_refusal "$session_transcript" "$dir")
    [ -z "$queued" ] || { print_pretooluse_deny "Blocked by the kc-process plugin: a pull request opens once the queue is answered. $queued"; exit 0; }
  fi
  is_review_skipped_by_plan "$dir" && return 0
  branch=$(resolve_branch "$rest" "$dir")
  if [ -n "$branch" ] && $STANDING_SKIP; then
    bash "$scripts_dir/branch-skip.sh" record "$branch" "$dir" || true
    return 0
  fi
  if [ -n "$branch" ] && bash "$scripts_dir/branch-skip.sh" check "$branch" "$dir" 2>/dev/null; then
    return 0
  fi
  $STANDING_SKIP && return 0
  if $CHAIN_MOVED_HEAD; then
    print_deny_reason "$MOVED_HEAD_REASON"
    exit 0
  fi
  head=$(resolve_head "$rest" "$dir")
  if [ -z "$head" ]; then
    print_deny "this command opens or hands over a PR, but the guard could not find the PR's head commit (run it from the repo, or name the PR number and --repo), so it cannot check for a review receipt."
    exit 0
  fi
  change_class=$(read_change_class "$dir" --head "$head")
  if ! is_small_class "$change_class" && ! (cd "$dir" 2>/dev/null && bash "$scripts_dir/ready-receipt.sh" check "$head" --pass) >/dev/null 2>&1; then
    print_deny "this command opens or hands over a PR, and its head commit $head has no kc-process:ready-for-human-review receipt." "$head" "$dir"
    exit 0
  fi
  check_checklist "$head" "$dir" || exit 0
}

main() {
  local input command dir
  input="$(cat)"
  command="$(extract_field "$input" command)"
  [ -n "$command" ] || exit 0
  case "$command" in
    *"$SKIP_TOKEN"*) exit 0 ;;
    *"$SKIP_BRANCH_TOKEN"*) STANDING_SKIP=true ;;
  esac
  dir="$(extract_field "$input" cwd)"
  session_transcript="$(extract_field "$input" transcript_path)"
  walk_segments "$command" "${dir:-$PWD}" check_hand_off_segment || true
  exit 0
}

main

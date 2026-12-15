#!/usr/bin/env bash
# PreToolUse guard for Bash: blocks a `git commit` until the content it would create has a clean
# kc-process:self-correct record. The first push already needs that record (guard-hand-off.sh); this
# moves the same check to the commit, so a gap shows before the person approved the work, not after.
#
# The tree the commit would create is computed on a temporary copy of the index, never the real one:
# the staged tree; with -a/--all the tracked changes too; with paths, those paths as the working tree
# has them; and any `git add` earlier in the same command replayed. It is checked with
# `self-correct-record.sh check <tree> --clean`. Read forms: -m, -am, --amend, `git -C <dir> commit`,
# and a commit after `cd` or `&&`.
#
# Refused first, whatever the record says: a commit that holds changes on a branch with no approved plan (kc-engineer's
# guard-shape.sh unapproved: no shape and plan with the person's typed approval, or no look-back approval), which
# only a script's write can have produced past the edit guards; the files are listed.
# Allowed with no check: a command that is not a commit (or only --dry-run or --help), a directory
# outside a git repo (no branch to read), a detached HEAD, the repo's default branch (as the push guard never blocks a
# push to it), a commit with no staged change (its tree is HEAD's), the commit that concludes a merge
# of the default branch (as staged), a command that changes what it commits after the guard has
# looked (a build step before the staging), a tree that cannot be computed, and a branch the remote
# already has: from its first push on, the push guard checks every push's content.
# KC_READY_SKIP=1 in the command passes (the person's words only, as for the push guard).
# KC_READY_SKIP=branch passes and records the branch's skip (branch-skip.sh), which the later commits
# and pushes of that branch honour.
#
# Output: the PreToolUse deny JSON on a blocked command, nothing otherwise. Always exits 0.
# Hook schema: https://code.claude.com/docs/en/hooks
#
# KC_GUARD_NO_JQ=1 forces the sed fallback for reading the payload (used by the tests).

# shellcheck disable=SC2329 # walk_segments calls check_segment by name, so shellcheck sees nothing below it used
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

readonly SKIP_TOKEN='KC_READY_SKIP=1'
readonly SKIP_BRANCH_TOKEN='KC_READY_SKIP=branch'
STANDING_SKIP=false

# True when the words after `git commit` only ask what it would do, or for help.
is_commit_preview() {
  local word
  for word in "$@"; do
    case "$word" in --dry-run | -h | --help) return 0 ;; esac
  done
  return 1
}

# Prints the git tree the commit with these words after `commit` would create, in directory $1;
# fails when it cannot be made.
get_would_be_tree() {
  local dir=$1 index_file scratch temp_index record record_dir record_words words=() paths=() path tree
  shift
  scratch=$(mktemp -d) || return 1
  temp_index="$scratch/index"
  while IFS= read -r path; do paths+=("$path"); done < <(get_commit_paths "$dir" "$@")
  if [ "${#paths[@]}" -gt 0 ]; then
    # `git commit <paths>` commits those paths as the working tree has them, over HEAD, ignoring the index.
    if git -C "$dir" rev-parse -q --verify HEAD >/dev/null 2>&1; then GIT_INDEX_FILE=$temp_index git -C "$dir" read-tree HEAD >/dev/null 2>&1; fi
    GIT_INDEX_FILE=$temp_index git -C "$dir" add -A -- "${paths[@]}" >/dev/null 2>&1
  else
    index_file=$(git -C "$dir" rev-parse --git-path index)
    case "$index_file" in /*) ;; *) index_file="$dir/$index_file" ;; esac
    cp "$index_file" "$temp_index" 2>/dev/null || true
    for record in ${CHAIN_STAGING[@]+"${CHAIN_STAGING[@]}"}; do
      record_dir=${record%%$'\t'*}
      record_words=${record#*$'\t'}
      [ "$record_dir" = "$dir" ] || continue
      read -ra words <<< "$record_words"
      # A replay git rejects is treated as add -A, so the tree errs toward more than the commit will hold.
      GIT_INDEX_FILE=$temp_index git -C "$dir" "${words[@]}" >/dev/null 2>&1 \
        || GIT_INDEX_FILE=$temp_index git -C "$dir" add -A >/dev/null 2>&1
    done
    if is_commit_staging_all "$@"; then GIT_INDEX_FILE=$temp_index git -C "$dir" add -u >/dev/null 2>&1; fi
  fi
  tree=$(GIT_INDEX_FILE=$temp_index git -C "$dir" write-tree 2>/dev/null)
  rm -rf "$scratch"
  [ -n "$tree" ] || return 1
  printf '%s' "$tree"
}

# True when branch $2 of the repository in $1 is on its remote (git ls-remote); also true when that
# cannot be read (no remote, no network), because the guard then cannot judge.
is_branch_on_remote() {
  local dir=$1 branch=$2 remote status=0
  remote=$(git -C "$dir" config "branch.$branch.pushRemote" 2>/dev/null) \
    || remote=$(git -C "$dir" config "branch.$branch.remote" 2>/dev/null) || remote=origin
  GIT_TERMINAL_PROMPT=0 git -C "$dir" ls-remote --exit-code --heads "$remote" "refs/heads/$branch" >/dev/null 2>&1 || status=$?
  [ "$status" != 2 ]
}

# True when $2 is the default branch of the repository in $1.
is_default_branch() {
  local dir=$1 branch=$2 remote default
  remote=$(git -C "$dir" config "branch.$branch.remote" 2>/dev/null) || remote=origin
  default=$(git -C "$dir" symbolic-ref --short -q "refs/remotes/$remote/HEAD" 2>/dev/null) || default=""
  default=${default#"$remote"/}
  if [ -n "$default" ]; then [ "$branch" = "$default" ]; return; fi
  case "$branch" in main | master) return 0 ;; esac
  return 1
}

# get_unapproved_files <dir> <head tree> <tree>: when the branch has no approved plan (kc-engineer's guard-shape.sh
# unapproved), sets unapproved_reason and unapproved_files to why and to the files the commit holds that differ
# from HEAD (not the commit step's own version bump) and succeeds; fails when the plan is approved or
# cannot be judged. The edit guards read command text, so a script's write got past them: the last net.
get_unapproved_files() {
  local dir=$1 head_tree=$2 tree=$3 engineer_root reviewer_root
  engineer_root=$(kit_plugin_root kc-engineer 2>/dev/null) || return 1
  reviewer_root=$(kit_plugin_root kc-reviewer 2>/dev/null) || return 1
  [ -f "$engineer_root/hooks/guard-shape.sh" ] || return 1
  unapproved_reason=$(bash "$engineer_root/hooks/guard-shape.sh" unapproved "$dir" "$session_transcript") && return 1
  unapproved_files=$(cd "$dir" && bash "$reviewer_root/scripts/tree-changes.sh" "$head_tree" "$tree" 2>/dev/null | head -n 20 | paste -sd ' ' -)
  [ -n "$unapproved_files" ]
}

deny_unapproved() {
  print_pretooluse_deny "Blocked by the kc-process plugin: this commit holds changes ($unapproved_files) on branch '$1', whose plan is not approved ($unapproved_reason). The edit guards refuse such edits, so these files came by another route, such as a script. Tell the person how each file changed and why, before going on; then write the shape and plan, propose them and wait for their typed approval. Don't work around this. Any other route is caught."
}

# $1 is the tree, $2 the branch.
deny_no_record() {
  print_pretooluse_deny "Blocked by the kc-process plugin: this commit's content (tree $1) has no clean kc-process:self-correct record, and branch '$2' is not on its remote yet. Run /kc-process:self-correct on this content until it is clean, then commit exactly what it reviewed (the record is keyed on the tree), so a gap shows now and not at the first push. Only when the user has said in their latest message to skip it, prefix the command with KC_READY_SKIP=1 (for all of this branch's commits and PRs: KC_READY_SKIP=branch once). Never add either on your own."
}

# Checks a commit; $1 is the directory, the rest the words after `commit`.
check_commit() {
  local dir=$1 branch tree head_tree planned_review
  shift
  is_commit_preview "$@" && return 0
  branch=$(git -C "$dir" symbolic-ref --short -q HEAD 2>/dev/null) || return 0
  is_default_branch "$dir" "$branch" && return 0
  if is_default_branch_merge "$dir" && ! is_commit_staging_all "$@"; then return 0; fi
  is_commit_unjudgeable "$dir" "$@" && return 0
  if $STANDING_SKIP; then
    bash "$scripts_dir/branch-skip.sh" record "$branch" "$dir" || true
    return 0
  fi
  bash "$scripts_dir/branch-skip.sh" check "$branch" "$dir" 2>/dev/null && return 0
  tree=$(get_would_be_tree "$dir" "$@") || return 0
  head_tree=$(git -C "$dir" rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null) || head_tree=$(git -C "$dir" hash-object -t tree /dev/null)
  [ "$tree" != "$head_tree" ] || return 0
  if get_unapproved_files "$dir" "$head_tree" "$tree"; then
    deny_unapproved "$branch"
    return 1
  fi
  bash "$scripts_dir/self-correct-record.sh" check "$tree" --clean >/dev/null 2>&1 && return 0
  is_branch_on_remote "$dir" "$branch" && return 0
  # The person's approved plan for this branch skips the review pass (process-plan.sh review 0).
  planned_review=$(get_plan_value review "$dir" "$session_transcript")
  [ "$planned_review" != 0 ] || return 0
  deny_no_record "$tree" "$branch"
  return 1
}

# Checks one shell segment of the command, run in directory $2.
check_segment() {
  local segment=$1 dir=$2 words_text words=()
  note_chain_segment "$segment" "$dir"
  words_text=$(git_words "$segment")
  [ -n "$words_text" ] || return 0
  read -ra words <<< "$words_text"
  parse_git_command "$dir" "${words[@]}"
  [ "${GIT_ARGS[0]:-}" = commit ] || return 0
  check_commit "$GIT_DIR" "${GIT_ARGS[@]:1}"
}

main() {
  local input command dir stripped segment
  input="$(cat)"
  command="$(extract_field "$input" command)"
  [ -n "$command" ] || exit 0
  # The skip token counts outside a commit message's quoted text, so a message that quotes it skips nothing.
  stripped=$(while IFS= read -r segment; do without_commit_message "$segment"; done <<EOF
$(split_segments "$command")
EOF
)
  case "$stripped" in
    *"$SKIP_TOKEN"*) exit 0 ;;
    *"$SKIP_BRANCH_TOKEN"*) STANDING_SKIP=true ;;
  esac
  dir="$(extract_field "$input" cwd)"
  session_transcript="$(extract_field "$input" transcript_path)"
  walk_segments "$command" "${dir:-$PWD}" check_segment || true
  exit 0
}

main

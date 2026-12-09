#!/usr/bin/env bash
# PreToolUse guard for Bash: a lesson PR ships with its ledger. In a repo whose
# .claude/hand-off-checklist.md front matter says `ledger: true`, `git push`, `gh pr create` and
# `gh pr merge` on a branch other than the default are denied until the branch's ledger folder
# passes `feedback-ledger.sh check` and ticks every box of kc-process:look-back's "## Checklist".
#
# The check runs with --held-by-cache-only: a held-by test is never run here (it runs twice, at HEAD and with
# the change reverted, which can pass the hook's time limit); its result is read from the run
# `feedback-ledger.sh check --repo <checkout> --base <ref>` recorded, and a held-by with none is a problem
# that says to run that check once.
#
# The ledger folder is $KC_LEDGER_DIR, or <git dir>/kc-ledger/<branch, with / as ->/ and holds
# feedback.tsv (`feedback-ledger.sh list`), ledger.tsv (a verdict per item) and checklist.md (the
# checklist with each box ticked, `- [x] §LB1 ...`). The boxes are read from the kc-process
# plugin installed beside this one; with none found, checklist.md must hold a ticked box and no
# unticked one. The block names each missing file, unticked box or ledger problem.
#
# A session whose loaded kc-process is older than the installed one (check-loaded-version.sh --print-stale)
# is refused `git commit`, `git push`, `gh pr create` and `gh pr merge` in such a repo until it reloads,
# and one command that commits then pushes is refused, since this guard reads HEAD before it runs.
#
# A command carrying the literal KC_LEDGER_SKIP=1 passes only when a message the user typed on this branch
# contains "skip ledger" (user_approved in lib/hook-input.sh): the user may waive the ledger for one
# PR (one that carries no lesson); the token without those words stays blocked.
#
# Armed only on a branch that carries lessons (branch_carries_lessons): its name starts with "lesson",
# or its changes since the base branch add a new checklist box line (`+- [ ] §`). Any other branch
# of a ledger repo is allowed.
#
# Output: the PreToolUse deny JSON on a blocked command, nothing otherwise. Always exits 0.
# KC_GUARD_NO_JQ=1 forces the sed fallback for reading the payload (used by the tests).

# shellcheck disable=SC2329 # walk_segments calls check_segment by name
set -u

scripts_dir=$(dirname "$0")
readonly SKIP_TOKEN='KC_LEDGER_SKIP=1'
readonly SKIP_PHRASE='skip ledger'
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"
# shellcheck source=lib/repo-paths.sh
. "$scripts_dir/lib/repo-paths.sh"

# True when the repo's hand-off checklist front matter has `ledger: true`.
is_lesson_repo() {
  local checklist="$1/.claude/hand-off-checklist.md"
  [ -f "$checklist" ] || return 1
  awk '
    { is_first_line = (NR == 1); is_fence = ($0 == "---") }
    is_first_line && !is_fence { exit 1 }
    !is_first_line && is_fence { closed = 1; exit }
    /^ledger:[[:space:]]*true/ { found = 1 }
    END { exit !(closed && found) }' "$checklist"
}

# Prints the box ids ("§LB1" ...) of kc-process:look-back's Checklist, or nothing when it is not installed.
get_topic_checklist_ids() {
  local skill="$scripts_dir"/../skills/look-back/SKILL.md
  [ -f "$skill" ] || return 0
  awk '/^## Checklist/ { in_list = 1; next } /^## / { in_list = 0 } in_list && /^- \[[ xX]\] §/ { if (match($0, /§[A-Za-z]+[0-9]+/)) print substr($0, RSTART, RLENGTH) }' "$skill" | sort -u
}

# Prints the first of the usual base branches that exists in the repo $1, or nothing.
get_base_ref() {
  local base_ref
  for base_ref in origin/HEAD origin/main origin/master main master; do
    if git -C "$1" rev-parse --verify -q "$base_ref" > /dev/null; then
      echo "$base_ref"
      return 0
    fi
  done
}

# True when branch $2 of the repo $1 carries lessons: its name starts with "lesson" (lesson-x,
# lessons/x), or its changes since the base branch (staged ones too) add a checklist box line.
branch_carries_lessons() {
  local dir=$1 branch=$2 base_ref merge_base
  case "$branch" in lesson*) return 0 ;; esac
  base_ref=$(get_base_ref "$dir")
  [ -n "$base_ref" ] || return 1
  merge_base=$(git -C "$dir" merge-base "$base_ref" HEAD 2>/dev/null) || return 1
  git -C "$dir" diff "$merge_base" 2>/dev/null | grep -Eq '^\+- \[ \] §'
}

# Prints each problem with the ledger folder $2 of the repo $1 on its own line.
get_ledger_problems() {
  local dir=$1 ledger_dir=$2 base_ref merge_base diff_file check_output check_summary check_args=() box_id missing_files="" file_name
  for file_name in feedback.tsv ledger.tsv checklist.md; do
    [ -f "$ledger_dir/$file_name" ] || missing_files="$missing_files $file_name"
  done
  if [ -n "$missing_files" ]; then
    echo "the ledger folder $ledger_dir is missing:$missing_files (run feedback-ledger.sh list, give each item a verdict, and tick the kc-process:look-back Checklist in checklist.md)"
    return 0
  fi
  base_ref=$(get_base_ref "$dir")
  diff_file=$(mktemp)
  if [ -n "$base_ref" ]; then
    merge_base=$(git -C "$dir" merge-base "$base_ref" HEAD 2>/dev/null || echo "$base_ref")
    git -C "$dir" diff "$merge_base" HEAD > "$diff_file"
    # --held-by-cache-only: see the header.
    check_args+=(--repo "$dir" --base "$merge_base" --held-by-cache-only)
  fi
  # The approved line's words must be ones the person typed in this session (kc-process:look-back §LB10).
  [ -z "${session_transcript:-}" ] || [ ! -r "$session_transcript" ] || check_args+=(--transcript "$session_transcript")
  if ! check_output=$(cd "$dir" && bash "$scripts_dir/feedback-ledger.sh" check "$ledger_dir/feedback.tsv" "$ledger_dir/ledger.tsv" --diff "$diff_file" ${check_args[@]+"${check_args[@]}"} 2>&1); then
    check_summary=$(printf '%s' "$check_output" | tr '\n' ' ' | cut -c1-500)
    echo "feedback-ledger.sh check: $check_summary"
  fi
  rm -f "$diff_file"
  local ids
  ids=$(get_topic_checklist_ids)
  if [ -n "$ids" ]; then
    for box_id in $ids; do
      grep -Eq "^[[:space:]]*-[[:space:]]+\[[xX]\][[:space:]]+$box_id([^0-9]|$)" "$ledger_dir/checklist.md" || echo "box $box_id of the kc-process:look-back Checklist is not ticked in $ledger_dir/checklist.md"
    done
  else
    grep -Eq '^[[:space:]]*-[[:space:]]+\[[xX]\]' "$ledger_dir/checklist.md" || echo "no box is ticked in $ledger_dir/checklist.md"
    ! grep -Eq '^[[:space:]]*-[[:space:]]+\[ \]' "$ledger_dir/checklist.md" || echo "a box is unticked in $ledger_dir/checklist.md"
  fi
}

# Checks one shell segment of the command, run in directory $2.
check_segment() {
  local segment=$1 dir=$2 git_args_text git_words_list=() is_target=false is_commit=false repo_dir branch ledger_dir problems problem_summary installed_versions planned_ledger
  note_chain_segment "$segment" "$dir"
  git_args_text=$(git_words "$segment")
  if [ -n "$git_args_text" ]; then
    read -ra git_words_list <<< "$git_args_text"
    parse_git_command "$dir" "${git_words_list[@]}"
    [ "${GIT_ARGS[0]:-}" = push ] && is_target=true
    [ "${GIT_ARGS[0]:-}" = commit ] && is_commit=true
    repo_dir=$GIT_DIR
  else
    repo_dir=$dir
  fi
  if printf '%s' "$segment" | grep -Eq "${GH_COMMAND_START}pr[[:space:]]+create([[:space:]]|$)" || is_merge_segment "$segment"; then is_target=true; fi
  $is_target || $is_commit || return 0
  is_lesson_repo "$repo_dir" || return 0
  # Armed only on a branch that carries lessons; any other branch of the repo is allowed.
  branch=$(git -C "$repo_dir" rev-parse --abbrev-ref HEAD 2>/dev/null) || return 0
  # A command that switches branch and then pushes is judged on a branch from before it: armed.
  if ! { $is_target && $CHAIN_MOVED_HEAD; } && ! branch_carries_lessons "$repo_dir" "$branch"; then return 0; fi
  # A session that never reloaded runs older guards than the repo's rules need.
  installed_versions=$(bash "$scripts_dir/check-loaded-version.sh" --print-stale 2>/dev/null)
  if [ -n "$installed_versions" ]; then
    print_pretooluse_deny "Blocked by the kc-process plugin: this session runs an older kc-process than the installed $installed_versions, so its guards lack the newer rules, and this repo ships lessons (ledger: true). Ask the person to type /reload-plugins (or start a new session) before committing, pushing or merging here."
    return 1
  fi
  # The branch and HEAD read below would be those from before this command's own commit or switch.
  if $is_target && $CHAIN_MOVED_HEAD; then
    print_pretooluse_deny "Blocked by the kc-process plugin: $MOVED_HEAD_REASON"
    return 1
  fi
  # A commit is subject to the stale-session check above only.
  $is_target || return 0
  case "$branch" in main | master | HEAD) return 0 ;; esac
  ledger_dir=$(get_ledger_dir "$repo_dir" "$branch")
  problems=$(get_ledger_problems "$repo_dir" "$ledger_dir")
  [ -n "$problems" ] || return 0
  # The person's approved plan for this branch skips the ledger (process-plan.sh ledger skip).
  planned_ledger=$(get_plan_value ledger "$repo_dir" "$session_transcript")
  [ "$planned_ledger" != skip ] || return 0
  problem_summary=$(printf '%s' "$problems" | tr '\n' ' ' | sed 's/["\\]//g' | cut -c1-900)
  print_pretooluse_deny "Blocked by the kc-process plugin: this is a lesson PR (the repo's hand-off checklist has ledger: true), and its ledger is not complete. $problem_summary Ask the user: only their typed words approve a skip. Only when the user's latest message says \"$SKIP_PHRASE\", prefix the command with $SKIP_TOKEN; never on your own."
  return 1
}

main() {
  local input command dir
  input="$(cat)"
  command="$(extract_field "$input" command)"
  [ -n "$command" ] || exit 0
  dir="$(extract_field "$input" cwd)"
  session_transcript="$(extract_field "$input" transcript_path)"
  case "$command" in
    *"$SKIP_TOKEN"*) ! user_approved "$session_transcript" "$SKIP_PHRASE" "${dir:-$PWD}" || exit 0 ;;
  esac
  walk_segments "$command" "${dir:-$PWD}" check_segment || true
  exit 0
}

main

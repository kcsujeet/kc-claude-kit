#!/usr/bin/env bash
# PreToolUse hook (Write, Edit, MultiEdit, Bash, REPL), two holds on the review flow.
#
# Edit lock: while topic reviewers grade a round (review-lock.sh start wrote <round-dir>/review.lock and registered it,
# lib/review-locks.sh, wherever the round folder is), an edit inside the repo the lock names is denied: the Write, Edit and MultiEdit tools, and a Bash command that redirects or tees into it,
# edits files in it (sed -i, rm, mv, cp, touch, mkdir, patch) or runs a git command that writes (checkout,
# restore, reset, clean, apply, stash, merge, rebase, commit, add, rm, mv and the like), and a REPL script whose
# write( or edit( names a path in it. The lock names one repo checkout, so another worktree is never held. Edits
# outside the repo (the pass folder, notes) pass. The guard reads text, never what a script it starts writes:
# report-locked-change.sh backs it after each call, and verify-topic-blocks.sh when the round closes, both by comparing
# the content with what review-lock.sh start recorded. verify-topic-blocks.sh lifts the lock when every block is in and its checks pass; a
# command containing the literal KC_REVIEW_LOCK_SKIP=1 passes, which the person's words allow for a hung round.
#
# Round hold: `review-lock.sh start <round-dir> <repo>` for a self-correct round `round-<k>` is refused when the
# branch's approved plan (kc-process's process-plan.sh rounds, the plan in the shape file) sets fewer than k review
# rounds, unless the person typed "approve extra round" once for each round past it. A branch with no plan file
# is not held here. The block tells the agent to give the person its reason, or skip the step.
#
# Walk hold: QA walks once, after the review is settled
# (kc-reviewer:code-review §G8). A walk receipt (walk-receipt.tsv) written into a round of a
# kc-process:self-correct pass (a `round-<k>` folder) is refused until the content has a clean record:
# `self-correct-record.sh check <tree> --clean`, the tree being the session checkout's working tree
# (tree-hash.sh). A walk run while a finding or a decision is still open walks code the next fix
# changes, so it is walked again.
#
# A standalone review (a teammate's PR, a review on request: no pass folder, no record) walks after its
# report, so its receipt is never held here; guard-github-post.sh holds the post until the receipt passes.
# A receipt is written by the Write, Edit or MultiEdit tool on a path ending walk-receipt.tsv, or by a
# Bash command that names walk-receipt.tsv after a redirection, tee, cp or mv.
# What the guard can't read (no jq, no kc-process plugin, no git checkout) lets the action through.
# Walk flag (qa-flag.sh, code-review §G8): a walk receipt of any review is refused while the flag is off, with the message
# that QA walks run only inside a review once it is settled or when the person allows it; the receipt that is let
# through turns the flag off and counts the walk. A write or deletion of the flag's state folder
# (${KC_QA_DIR:-~/.claude/kc-qa}) by any route but qa-flag.sh is refused.
# Always exits 0. Hook schema: https://code.claude.com/docs/en/hooks
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
# shellcheck source=lib/hook-payload.sh
. "$scripts_dir/lib/hook-payload.sh"
# shellcheck source=lib/review-locks.sh
. "$scripts_dir/lib/review-locks.sh"

readonly RECEIPT_NAME=walk-receipt.tsv
readonly NO_WORKAROUND="Don't work around this. Any other route is caught."
readonly LOCK_SKIP_TOKEN='KC_REVIEW_LOCK_SKIP=1'
# Git commands that change the checkout, its index or its history.
readonly GIT_WRITE_VERBS='add|commit|checkout|switch|restore|reset|clean|apply|am|stash|merge|rebase|cherry-pick|revert|rm|mv|pull'

# Prints the walk receipt path the action writes, or nothing.
get_receipt_path() {
  local file_path command
  case "$tool_name" in
    Write | Edit | MultiEdit)
      file_path=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
      [ "$(basename "$file_path")" != "$RECEIPT_NAME" ] || printf '%s\n' "$file_path"
      ;;
    Bash)
      command=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
      printf '%s' "$command" | grep -Eq "(>>?|tee( -a)?|cp|mv)[[:space:]]+[^;&|]*$RECEIPT_NAME" || return 0
      printf '%s' "$command" | grep -oE "[^[:space:]\"'<>|;&]*$RECEIPT_NAME" | tail -n 1
      ;;
  esac
  return 0
}

# Prints the repo root of each open review round.
get_locked_repos() {
  local lock_file
  while IFS= read -r lock_file; do
    [ -z "$lock_file" ] || get_lock_value "$lock_file" repo
  done < <(list_locks)
}

# Prints the physical path of <path> (relative to the session's folder): its nearest existing folder resolved, the rest after it.
get_physical_path() {
  local path=$1 rest="" dir
  case "$path" in /*) ;; *) path=$session_cwd/$path ;; esac
  dir=$path
  while [ ! -d "$dir" ] && [ "$dir" != / ]; do
    rest=/$(basename "$dir")$rest
    dir=$(dirname "$dir")
  done
  printf '%s%s\n' "$(cd -P "$dir" 2>/dev/null && pwd -P)" "$rest"
}

# True when <path> is inside the repo <repo>; sets blocked_word to <path> as written when it is.
blocked_word=""
is_in_repo() {
  case "$(get_physical_path "$1")/" in "$2"/*) blocked_word=$1; return 0 ;; *) return 1 ;; esac
}

# True when one segment of a Bash command (words in $@) writes inside <repo>: its redirects, and the files a
# writing command names.
segment_writes_in_repo() {
  local repo=$1 verb="" git_dir=$session_cwd word previous="" has_in_place=false is_git=false git_verb_seen=false
  local targets=() candidates=()
  shift
  for word in "$@"; do
    case "$word" in
      *'>&'* | '>/dev/null' | '2>/dev/null' | '&>/dev/null') previous=$word; continue ;;
    esac
    case "$previous" in
      '>' | '>>' | '2>' | '&>') targets+=("$word"); previous=$word; continue ;;
    esac
    case "$word" in
      '>' | '>>' | '2>' | '&>') ;;
      [0-9]'>>'* | [0-9]'>'* | '>>'* | '>'* | '&>'*) targets+=("$(printf '%s' "$word" | sed -E 's/^[0-9&]*>>?//')") ;;
      *=*) [ -n "$verb" ] || continue
           candidates+=("$word") ;;
      *)
        if [ -z "$verb" ]; then
          verb=$(basename "$word")
          [ "$verb" != git ] || is_git=true
        elif $is_git && ! $git_verb_seen; then
          if [ "$previous" = -C ]; then git_dir=$word
          else
            case "$word" in
              -C | -c) ;;
              -*) ;;
              *) git_verb_seen=true; printf '%s' "$word" | grep -Eqx "$GIT_WRITE_VERBS" && is_in_repo "$git_dir" "$repo" && return 0 ;;
            esac
          fi
        else
          case "$word" in
            -i* | --in-place* | -pi* | -ni*) has_in_place=true ;;
            -*) ;;
            *) candidates+=("$word") ;;
          esac
        fi ;;
    esac
    previous=$word
  done
  for word in "${targets[@]+"${targets[@]}"}"; do
    case "$word" in /dev/null | '&'* | '') continue ;; esac
    ! is_in_repo "$word" "$repo" || return 0
  done
  case "$verb" in
    rm | rmdir | touch | mkdir | mv | tee | truncate | ln | install) for word in "${candidates[@]+"${candidates[@]}"}"; do ! is_in_repo "$word" "$repo" || return 0; done ;;
    cp) [ "${#candidates[@]}" -eq 0 ] || ! is_in_repo "${candidates[${#candidates[@]}-1]}" "$repo" || return 0 ;;
    sed | perl | patch | ed) if $has_in_place || [ "$verb" = patch ] || [ "$verb" = ed ]; then
        for word in "${candidates[@]+"${candidates[@]}"}"; do [ -e "$(get_physical_path "$word")" ] && is_in_repo "$word" "$repo" && return 0; done
      fi ;;
  esac
  return 1
}

# True when the Bash command writes inside <repo>.
command_writes_in_repo() {
  local repo=$1 command=$2 segment words
  while IFS= read -r segment || [ -n "$segment" ]; do
    [ -n "$segment" ] || continue
    set -f
    # shellcheck disable=SC2206 # word splitting is the point; globbing is off
    words=($segment)
    set +f
    [ "${#words[@]}" -gt 0 ] || continue
    segment_writes_in_repo "$repo" "${words[@]}" && return 0
  done < <(printf '%s' "$command" | tr -d "\"'" | sed -E 's/&&/\n/g; s/\|\|/\n/g; s/[;|]/\n/g; s/>>?/ & /g; s/ ([0-9]) >/ \1>/g')
  return 1
}

# Prints "<repo><TAB><path or word written>" when the action is an edit inside a locked repo, nothing otherwise.
get_locked_edit() {
  local repo file_path command
  while IFS= read -r repo; do
    [ -n "$repo" ] || continue
    case "$tool_name" in
      Write | Edit | MultiEdit)
        file_path=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
        [ -z "$file_path" ] || ! is_in_repo "$file_path" "$repo" || { printf '%s\t%s\n' "$repo" "$file_path"; return 0; } ;;
      Bash)
        command=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
        case "$command" in *"$LOCK_SKIP_TOKEN"*) return 0 ;; esac
        ! command_writes_in_repo "$repo" "$command" || { printf '%s\t%s\n' "$repo" "$blocked_word"; return 0; } ;;
      REPL)
        # shellcheck source=/dev/null
        . "$(kit_plugin_root kc-handbook)/scripts/lib/shell-write-targets.sh" 2>/dev/null || return 0
        while IFS= read -r file_path; do
          [ -n "$file_path" ] || continue
          file_path=$(resolve_shell_path "$file_path" "$session_cwd")
          ! is_in_repo "$file_path" "$repo" || { printf '%s\t%s\n' "$repo" "$file_path"; return 0; }
        done <<< "$(get_repl_write_targets "$(printf '%s' "$payload" | jq -r '.tool_input.code // empty' 2>/dev/null)")" ;;
    esac
  done < <(get_locked_repos)
  return 0
}

# True when <dir> is a round of a self-correct pass.
is_pass_round() {
  basename "$1" | grep -Eqx 'round-[0-9]+'
}

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
[ "$(printf '%s' "$payload" | jq -r '.hook_event_name // empty' 2>/dev/null)" = PreToolUse ] || exit 0
tool_name=$(printf '%s' "$payload" | jq -r '.tool_name // empty' 2>/dev/null)
session_cwd=$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$session_cwd" ] || session_cwd=$PWD

# Prints "<k> <repo>" when the action is a Bash command that starts review round k of a pass, nothing otherwise.
get_round_start() {
  local command words word_list=() round_name round_dir repo
  [ "$tool_name" = Bash ] || return 0
  command=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
  printf '%s' "$command" | grep -Eq 'review-lock\.sh"?[[:space:]]+start[[:space:]]' || return 0
  words=$(printf '%s' "$command" | sed -E 's/^.*review-lock\.sh"?[[:space:]]+start[[:space:]]+//' | tr -d "\"'" | sed -E 's/[;&|].*$//')
  read -ra word_list <<< "$words"
  round_dir=${word_list[0]:-}
  repo=${word_list[1]:-}
  is_pass_round "$round_dir" || return 0
  case "$repo" in /*) ;; *) repo=$session_cwd/$repo ;; esac
  round_name=$(basename "$round_dir")
  printf '%s %s\n' "${round_name#round-}" "$repo"
}

round_start=$(get_round_start)
if [ -n "$round_start" ]; then
  process_root=$(kit_plugin_root kc-process 2>/dev/null) || process_root=""
  if [ -f "$process_root/scripts/process-plan.sh" ]; then
    round_block=$(bash "$process_root/scripts/process-plan.sh" rounds "${round_start%% *}" --dir "${round_start#* }" \
      --transcript "$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)") || {
      round_block="$round_block $NO_WORKAROUND"
      printf '%s' "$round_block" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
      exit 0
    }
  fi
fi

locked_edit=$(get_locked_edit)
if [ -n "$locked_edit" ]; then
  locked_repo=${locked_edit%%$'\t'*}
  locked_word=${locked_edit#*$'\t'}
  lock_reason="Blocked by the kc-reviewer plugin: A review round is open. Note this change and build it after the round ends. Topic reviewers are grading a saved diff of $locked_repo, and an edit to it now changes what they grade. Wait until every block is in and verify-topic-blocks.sh passes on the round (it lifts the lock). Edits outside the repo, such as the pass folder, are allowed. When the person says the round is hung, run KC_REVIEW_LOCK_SKIP=1 bash \"$scripts_dir/review-lock.sh\" lift <round-dir>. $NO_WORKAROUND"
  case "$locked_word" in
    *'$'*) lock_reason="$lock_reason This path uses a variable the guard can't read. Write the full path and run it again." ;;
  esac
  printf '%s' "$lock_reason" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
  exit 0
fi

# Prints the path the action writes inside the QA flag folder (qa-flag.sh's state), nothing otherwise. Only qa-flag.sh
# moves the flag, so a write or a deletion there by any other route is refused.
get_qa_state_write() {
  local qa_dir file_path command
  qa_dir=$(get_physical_path "${KC_QA_DIR:-$HOME/.claude/kc-qa}")
  case "$tool_name" in
    Write | Edit | MultiEdit)
      file_path=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
      [ -z "$file_path" ] || ! is_in_repo "$file_path" "$qa_dir" || printf '%s\n' "$file_path" ;;
    Bash)
      command=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
      # A leading ~ or $HOME names the home folder, and the folder's own variable names it too.
      command=$(printf '%s' "$command" | sed -e "s|~/|$HOME/|g" -e "s|\$HOME/|$HOME/|g" -e "s|\${HOME}/|$HOME/|g" -e "s|\$KC_QA_DIR|$qa_dir|g" -e "s|\${KC_QA_DIR}|$qa_dir|g")
      ! command_writes_in_repo "$qa_dir" "$command" || printf '%s\n' "$blocked_word" ;;
    REPL)
      # shellcheck source=/dev/null
      . "$(kit_plugin_root kc-handbook)/scripts/lib/shell-write-targets.sh" 2>/dev/null || return 0
      while IFS= read -r file_path; do
        [ -n "$file_path" ] || continue
        file_path=$(resolve_shell_path "$file_path" "$session_cwd")
        ! is_in_repo "$file_path" "$qa_dir" || { printf '%s\n' "$file_path"; return 0; }
      done <<< "$(get_repl_write_targets "$(printf '%s' "$payload" | jq -r '.tool_input.code // empty' 2>/dev/null)")" ;;
  esac
  return 0
}

qa_state_write=$(get_qa_state_write)
if [ -n "$qa_state_write" ]; then
  print_deny_reason "Blocked by the kc-reviewer plugin: the QA walk flag is moved only by qa-flag.sh, which checks proof ($qa_state_write is its state). Run qa-flag.sh on or off with the proof it asks for. $NO_WORKAROUND"
  exit 0
fi

receipt_path=$(get_receipt_path)
[ -n "$receipt_path" ] || exit 0
case "$receipt_path" in /*) ;; *) receipt_path=$session_cwd/$receipt_path ;; esac

# The walk flag: a walk receipt is written only while the flag is on (qa-flag.sh), for a pass round or a standalone review.
flag_script=$scripts_dir/qa-flag.sh
flag_status=$(bash "$flag_script" status --dir "$session_cwd" 2>/dev/null) || {
  print_deny_reason "Blocked by the kc-reviewer plugin: QA walks run only after a settled code review, and the walk switch for this checkout is off. Turn it on with kc-reviewer's qa-flag.sh: on --own after your own change's clean record, or on --report <report> after a teammate's review. It names each finding not yet settled; settle those, and never ask the person to allow the walk. $NO_WORKAROUND"
  exit 0
}

# Walking is allowed, so the receipt ends the walk: the flag goes off and this content's walk is counted.
end_walk() { bash "$flag_script" off --walked --dir "$session_cwd" >/dev/null 2>&1; exit 0; }

# The person's words allowed this walk: the review's record does not hold it.
[ "${flag_status#on }" != person ] || end_walk
is_pass_round "$(dirname "$receipt_path")" || end_walk

process_root=$(kit_plugin_root kc-process) || end_walk
record_script=$process_root/scripts/self-correct-record.sh
[ -f "$record_script" ] || end_walk
tree=$(cd "$session_cwd" 2>/dev/null && bash "$scripts_dir/tree-hash.sh" 2>/dev/null) || end_walk
(cd "$session_cwd" && bash "$record_script" check "$tree" --clean) >/dev/null 2>&1 && end_walk

block_reason="Blocked by the kc-reviewer plugin: QA walks once, after the review is settled (code-review §G8), and this content (tree $tree) has no clean kc-process:self-correct record, so a finding or a decision is still open. Settle each one (fix it, drop it with its reason, or move it to a named ticket or pull request), write the record (self-correct-record.sh write names any left), then walk the finished change and write $RECEIPT_NAME. A walk finding is fixed and settled in final.txt; a product call goes to the person first. $NO_WORKAROUND"
print_deny_reason "$block_reason"
exit 0

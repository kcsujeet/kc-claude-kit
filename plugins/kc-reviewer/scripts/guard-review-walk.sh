#!/usr/bin/env bash
# PreToolUse hook (Write, Edit, MultiEdit, Bash), two holds on the review flow.
#
# Edit lock: while topic reviewers grade a round (review-lock.sh start wrote <round-dir>/review.lock
# under ${KC_REVIEW_LOCK_ROOT:-${TMPDIR:-/tmp}}/kc-pass-*/round-*/ or kc-review-*/), an edit inside the repo the
# lock names is denied: the Write, Edit and MultiEdit tools, and a Bash command that redirects or tees into it,
# edits files in it (sed -i, rm, mv, cp, touch, mkdir, patch) or runs a git command that writes (checkout,
# restore, reset, clean, apply, stash, merge, rebase, commit, add, rm, mv and the like). Edits outside the repo (the
# pass folder, notes) pass. verify-topic-blocks.sh lifts the lock when every block is in and its checks pass; a
# command containing the literal KC_REVIEW_LOCK_SKIP=1 passes, which the person's words allow for a hung round.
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
# Always exits 0. Hook schema: https://code.claude.com/docs/en/hooks
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"

readonly RECEIPT_NAME=walk-receipt.tsv
readonly LOCK_NAME=review.lock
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

# Prints the repo root of each review lock under the lock root.
get_locked_repos() {
  local lock_root=${KC_REVIEW_LOCK_ROOT:-${TMPDIR:-/tmp}} lock
  for lock in "$lock_root"/kc-pass-*/round-*/"$LOCK_NAME" "$lock_root"/kc-review-*/"$LOCK_NAME"; do
    [ -f "$lock" ] || continue
    sed -n 's/^repo=//p' "$lock" | head -n 1
  done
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

# True when <path> is inside the repo <repo>.
is_in_repo() {
  case "$(get_physical_path "$1")/" in "$2"/*) return 0 ;; *) return 1 ;; esac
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

# Prints the lock's repo when the action is an edit inside it, nothing otherwise.
get_locked_edit() {
  local repo file_path command
  while IFS= read -r repo; do
    [ -n "$repo" ] || continue
    case "$tool_name" in
      Write | Edit | MultiEdit)
        file_path=$(printf '%s' "$payload" | jq -r '.tool_input.file_path // empty' 2>/dev/null)
        [ -z "$file_path" ] || ! is_in_repo "$file_path" "$repo" || { printf '%s\n' "$repo"; return 0; } ;;
      Bash)
        command=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null)
        case "$command" in *"$LOCK_SKIP_TOKEN"*) return 0 ;; esac
        ! command_writes_in_repo "$repo" "$command" || { printf '%s\n' "$repo"; return 0; } ;;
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

locked_repo=$(get_locked_edit)
if [ -n "$locked_repo" ]; then
  lock_reason="Blocked by the kc-reviewer plugin: topic reviewers are grading a saved diff of $locked_repo, and an edit to it now changes what they grade. Wait until every block is in and verify-topic-blocks.sh passes on the round (it lifts the lock). Edits outside the repo, such as the pass folder, are allowed. When the person says the round is hung, run KC_REVIEW_LOCK_SKIP=1 bash \"$scripts_dir/review-lock.sh\" lift <round-dir>."
  printf '%s' "$lock_reason" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
  exit 0
fi

receipt_path=$(get_receipt_path)
[ -n "$receipt_path" ] || exit 0
case "$receipt_path" in /*) ;; *) receipt_path=$session_cwd/$receipt_path ;; esac
is_pass_round "$(dirname "$receipt_path")" || exit 0

process_root=$(kit_plugin_root kc-process) || exit 0
record_script=$process_root/scripts/self-correct-record.sh
[ -f "$record_script" ] || exit 0
tree=$(cd "$session_cwd" 2>/dev/null && bash "$scripts_dir/tree-hash.sh" 2>/dev/null) || exit 0
(cd "$session_cwd" && bash "$record_script" check "$tree" --clean) >/dev/null 2>&1 && exit 0

block_reason="Blocked by the kc-reviewer plugin: QA walks once, after the review is settled (code-review §G8), and this content (tree $tree) has no clean kc-process:self-correct record, so a finding or a decision is still open. Finish the rounds, write the record (self-correct-record.sh write), then walk the finished change and write $RECEIPT_NAME. A walk finding is fixed and settled in final.txt; a product call goes to the person first."
printf '%s' "$block_reason" | jq -Rsc '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: .}}'
exit 0

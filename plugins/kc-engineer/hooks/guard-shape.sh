#!/usr/bin/env bash
# PreToolUse guard (kc-engineer:shape-the-change): the edit guard. On a branch other than the default one, every
# edit to a file inside the checkout is denied until the work has its approval on file, and the kind of work
# decides which approval:
#   - a task (any branch): the shape file ($(git rev-parse --git-path kc-shape)/<branch>.md) holds the design and the
#     plan steps (§SH17 approval line, `- path:` lines, `- step <name>:` lines). `process-plan.sh approved` (kc-process)
#     checks that the approval words are the whole of a message the person typed in this session's transcript
#     (never the agent's own words, a message another session relayed, or a `trivial:` line), that the plan is
#     complete, and that the file edited and every file the branch changes are inside the approved paths. A
#     change that grows past them voids the approval: the agent proposes the new plan and waits for a new typed
#     approval.
#   - a look-back (a branch named lesson*, or one with a ledger folder: $KC_LEDGER_DIR, or
#     <git dir>/kc-ledger/<branch, with / as ->): the ledger's lookback-feedback.tsv holds `approved<TAB><words>`,
#     judged by `feedback-ledger.sh approval`: typed by the person and naming the look-back. A shape or plan
#     approval never opens a look-back, and look-back words never open a task.
# Reads the Edit, Write and MultiEdit tools, and best effort the text of a Bash command or REPL script
# (redirects, tee, sed -i, cp, mv, install, rsync, write( and edit( calls), never what a script it starts writes.
# That is the backstop's job: as a Stop hook (end of each agent turn) it reports any change in the worktree since HEAD
# on a branch with no approved plan, once per content, and blocks the stop until the agent explains the files to
# the person; `guard-shape.sh unapproved <dir> [<transcript>]` tells the push guard (kc-process) the same state.
# Never denies the default branch, a detached head, a path outside a checkout, or a file in a git dir (the shape
# file, the plan, the ledger folder). Needs jq and kc-process (it runs its scripts) to judge an approval; with
# jq missing it allows, and with kc-process missing a task falls back to the approval line's format. Prints the
# deny JSON or nothing.
set -u

readonly DEFAULT_BRANCHES='^(main|master|develop|trunk)$'
readonly NO_WORKAROUND="Don't work around this. Any other route is caught."
# Every message that waits on the person's typed words says where a worker's person types them.
readonly WORKER_APPROVAL="In a worker session another session types into, the person's words are read from their own session (CLAUDE_PERSON_TRANSCRIPT): they approve there, never in the worker, and the work goes on once they have."

hook_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../scripts/lib/kit-path.sh
. "$hook_dir/../scripts/lib/kit-path.sh"

# Prints the value of a jq path in the hook payload, empty when absent.
get_field() {
  printf '%s' "$1" | jq -r "$2 // empty" 2>/dev/null
}

escape_json() {
  local text=$1
  text=${text//\\/\\\\}
  text=${text//\"/\\\"}
  text=${text//$'\t'/ }
  printf '%s' "$text" | awk 'BEGIN { ORS = "" } { if (NR > 1) print "\\n"; print }'
}

# Prints the nearest existing folder of a path, to run git from.
get_existing_folder() {
  local folder
  folder=$(dirname "$1")
  while [ ! -d "$folder" ] && [ "$folder" != / ] && [ "$folder" != . ]; do folder=$(dirname "$folder"); done
  printf '%s\n' "$folder"
}

# get_held_checkout <path>: sets edit_repo (the checkout's top level) and edit_branch for a path the guard holds;
# fails for a path it never holds: outside a checkout, a detached head, the default branch, a file in a git dir.
get_held_checkout() {
  local folder default_ref physical top_real
  folder=$(get_existing_folder "$1")
  [ -d "$folder" ] || return 1
  edit_repo=$(git -C "$folder" rev-parse --show-toplevel 2>/dev/null) || return 1
  edit_branch=$(git -C "$folder" symbolic-ref --quiet --short HEAD 2>/dev/null) || return 1
  [[ "$edit_branch" =~ $DEFAULT_BRANCHES ]] && return 1
  default_ref=$(git -C "$folder" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
  [ "$edit_branch" = "${default_ref#origin/}" ] && return 1
  physical=$(cd -P "$folder" 2>/dev/null && pwd -P)${1#"$folder"}
  top_real=$(cd -P "$edit_repo" 2>/dev/null && pwd -P)
  case "$physical" in "$top_real"/.git | "$top_real"/.git/*) return 1 ;; esac
  return 0
}

# get_ledger_dir <repo> <branch>: the branch's ledger folder.
get_ledger_dir() {
  [ -z "${KC_LEDGER_DIR:-}" ] || { printf '%s\n' "$KC_LEDGER_DIR"; return 0; }
  printf '%s/kc-ledger/%s\n' "$(git -C "$1" rev-parse --absolute-git-dir)" "${2//\//-}"
}

# Succeeds when the shape file holds a ticked approval line with quoted words (the fallback with no kc-process).
has_approval_line() {
  grep -Eq '^[[:space:]]*- \[[xX]\] §SH17 approval: "[^"]*[^"[:space:]][^"]*"' "$1"
}

# print_deny <reason>: prints the PreToolUse deny JSON.
print_deny() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(escape_json "$1")"
}

# check_approval <repo> <branch> <path> <transcript>: judges the work on <branch> of <repo> (<path>: the file being
# edited, empty for the whole branch). Succeeds when it is approved or the guard cannot judge it; fails when it is
# held, with approval_kind (look-back or task), approval_problems, approval_ledger_file and approval_shape_file set.
check_approval() {
  local repo=$1 branch=$2 path=$3 transcript=$4 process_root process_script ledger_dir
  process_root=$(kit_plugin_root kc-process 2>/dev/null) || process_root=""
  process_script=$process_root/scripts/process-plan.sh
  ledger_dir=$(get_ledger_dir "$repo" "$branch")
  if [[ "$branch" == lesson* ]] || [ -d "$ledger_dir" ]; then
    # A look-back: its approval is in its ledger folder, and nothing else opens it.
    approval_kind=look-back
    case "$path" in "$ledger_dir"/*) return 0 ;; esac
    [ -f "$process_root/scripts/feedback-ledger.sh" ] || return 0
    approval_ledger_file=$ledger_dir/lookback-feedback.tsv
    if [ -z "$transcript" ] || [ ! -r "$transcript" ]; then
      approval_problems="the session transcript (${transcript:-none given}) cannot be read, so no approval can be checked"
    elif [ ! -f "$approval_ledger_file" ]; then
      approval_problems="no $approval_ledger_file yet"
    else
      approval_problems=$(bash "$process_root/scripts/feedback-ledger.sh" approval "$approval_ledger_file" "$transcript" 2>&1) && return 0
    fi
    return 1
  fi
  approval_kind=task
  approval_shape_file=$(cd "$repo" && git rev-parse --path-format=absolute --git-path "kc-shape/$branch.md" 2>/dev/null)
  if [ -f "$process_script" ]; then
    approval_problems=$(bash "$process_script" approved --dir "$repo" --transcript "$transcript" --target "$path") && return 0
  elif [ ! -f "$approval_shape_file" ]; then
    approval_problems="no shape file at $approval_shape_file"
  elif has_approval_line "$approval_shape_file"; then
    return 0
  else
    approval_problems="no approval line (- [x] §SH17 approval: \"<the persons words>\")"
  fi
  return 1
}

# print_held_deny <path>: prints the deny JSON for an edit of <path> that check_approval held.
print_held_deny() {
  if [ "$approval_kind" = look-back ]; then
    print_deny "Blocked by the kc-engineer plugin: this branch is a look-back (a lessons branch or one with a ledger folder), and the person has not approved the look-back, so nothing may be edited, prose included ($1). Discuss every lesson with the person; when they type \"approve the look-back\" (or similar), record their words as one line, approved<TAB><their words, quoted exactly>, in $approval_ledger_file; never write them yourself. A shape or plan approval does not open a look-back. $WORKER_APPROVAL $NO_WORKAROUND Now: $approval_problems"
  else
    print_deny "Blocked by the kc-engineer plugin: this edits a file ($1) on a branch whose plan is not approved. Write the shape and the plan steps (review rounds, qa, video, each with a reason, and the paths the work stays inside) in the shape file ($approval_shape_file) with kc-engineer:shape-the-change, propose both to the person in one message, and wait: their typed approval words go on its §SH17 line (the whole of a message they typed; never your own words, a relayed message or a trivial: line). $WORKER_APPROVAL A plan the work outgrew needs a new proposal and a new typed approval. Every file in the checkout is held, tests included. $NO_WORKAROUND Problems:\n$approval_problems"
  fi
}

# Reads the payload, collects the files it writes and prints the deny JSON for the first one whose branch has
# no approval for its kind of work.
handle_shape_hook() {
  local hook_input=$1 tool_name dir shell_command target path transcript targets=''
  tool_name=$(get_field "$hook_input" '.tool_name')
  dir=$(get_field "$hook_input" '.cwd')
  [ -n "$dir" ] || dir=$PWD
  transcript=$(get_field "$hook_input" '.transcript_path')
  case "$tool_name" in
    Edit | Write | MultiEdit)
      target=$(get_field "$hook_input" '.tool_input.file_path')
      [ -n "$target" ] && targets=$target
      ;;
    Bash | REPL)
      # Only a shell command or a script needs the readers: without them Edit and Write stay held.
      # shellcheck source=/dev/null
      . "$(kit_plugin_root kc-handbook)/scripts/lib/shell-write-targets.sh" 2>/dev/null || exit 0
      if [ "$tool_name" = Bash ]; then
        shell_command=$(get_field "$hook_input" '.tool_input.command')
        dir=$(get_shell_command_dir "$shell_command" "$dir")
        targets=$(get_shell_write_targets "$shell_command")
      else
        targets=$(get_repl_write_targets "$(get_field "$hook_input" '.tool_input.code')")
      fi
      ;;
    *) exit 0 ;;
  esac
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    # A flag is no path, and a command's or script's variable or substitution names none that can be read: the
    # Stop hook and the first push report what such a write changed.
    case "$tool_name:$path" in Bash:-* | REPL:-*) continue ;; esac
    case "$path" in /*) ;; \~/*) path=$HOME/${path#\~/} ;; *) path=$dir/$path ;; esac
    case "$tool_name:$path" in Bash:*\$* | REPL:*\$*) continue ;; esac
    get_held_checkout "$path" || continue
    check_approval "$edit_repo" "$edit_branch" "$path" "$transcript" && continue
    print_held_deny "$path"
    exit 0
  done <<< "$targets"
  exit 0
}

# The end of an agent turn (Stop): a script can write a file no hook read in a command's text, so on a branch whose
# work is held (no approved plan, or a look-back with no approval) any change in the worktree since HEAD is
# reported once, with its files, and the stop is blocked until the agent explains them to the person. The reported
# content is remembered (<git dir>/kc-stray/<branch>), so the same content is not reported twice; a new change is.
handle_stop_hook() {
  local hook_input=$1 dir transcript reviewer_root head_tree now_tree changed state_file
  [ "$(get_field "$hook_input" '.stop_hook_active')" != true ] || exit 0
  dir=$(get_field "$hook_input" '.cwd')
  [ -n "$dir" ] || dir=$PWD
  transcript=$(get_field "$hook_input" '.transcript_path')
  get_held_checkout "$dir/." || exit 0
  check_approval "$edit_repo" "$edit_branch" "" "$transcript" && exit 0
  reviewer_root=$(kit_plugin_root kc-reviewer 2>/dev/null) || exit 0
  head_tree=$(git -C "$edit_repo" rev-parse -q --verify 'HEAD^{tree}' 2>/dev/null) || exit 0
  now_tree=$(cd "$edit_repo" && bash "$reviewer_root/scripts/tree-hash.sh" 2>/dev/null) || exit 0
  changed=$(cd "$edit_repo" && bash "$reviewer_root/scripts/tree-changes.sh" "$head_tree" "$now_tree" 2>/dev/null)
  [ -n "$changed" ] || exit 0
  state_file=$(git -C "$edit_repo" rev-parse --absolute-git-dir)/kc-stray/${edit_branch//\//-}
  [ "$(cat "$state_file" 2>/dev/null)" != "$now_tree" ] || exit 0
  mkdir -p "$(dirname "$state_file")" && printf '%s\n' "$now_tree" > "$state_file"
  printf '{"decision":"block","reason":"%s"}\n' "$(escape_json "Blocked by the kc-engineer plugin: this branch's work is not approved, yet the worktree changed since HEAD in files no edit guard saw written (a script or another route): $(printf '%s' "$changed" | head -n 20 | paste -sd ' ' -). Tell the person how each file changed and why, before going on; then write the shape and plan, propose them and wait for their typed approval. $WORKER_APPROVAL $NO_WORKAROUND Not approved: $approval_problems")"
}

# unapproved <dir> [<transcript>]: for the push guard (kc-process). Prints why and fails when the branch checked
# out in <dir> is held with no approval; succeeds and prints nothing otherwise.
run_unapproved() {
  get_held_checkout "${1:-.}/." || return 0
  check_approval "$edit_repo" "$edit_branch" "" "${2:-}" && return 0
  printf '%s\n' "$approval_problems"
  return 1
}

if [ "${1:-}" = unapproved ]; then
  command -v jq >/dev/null 2>&1 || exit 0
  run_unapproved "${2:-.}" "${3:-}"
  exit $?
fi
command -v jq >/dev/null 2>&1 || exit 0
hook_payload=$(cat)
case "$(get_field "$hook_payload" '.hook_event_name')" in
  Stop) handle_stop_hook "$hook_payload" ;;
  *) handle_shape_hook "$hook_payload" ;;
esac

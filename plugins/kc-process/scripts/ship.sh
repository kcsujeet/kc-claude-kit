#!/usr/bin/env bash
# Once the review and QA are clean and the queue is empty, the work is committed and shipped with no question asked
# (kc-process:do-a-task). Everything that could stop the commit, the push or the pull request is checked first.
#
#   ship.sh --transcript <file> [--dir <dir>] [--text <file>]
#       Prints each problem and exits 1, or prints the commands left, one per line and in order (commit, receipt, push,
#       pull request), and exits 0. Run them in one call, each as its own command: every guard still reads each. It
#       checks that:
#         - the session's queue is empty (feedback-queue.sh check);
#         - the work is on a branch of its own, and the default branch (fetched) is merged in;
#         - the commit guards that judge the content (CONTENT_GUARDS) would let it through, with everything in it staged.
#           guard-publish-noise.sh and guard-unchecked-claim.sh read the commit's message, so they speak at the commit;
#         - the changed files pass the repo's lint, and a public repo's change names no private term, as the push asks;
#         - the content has a clean kc-process:self-correct record, and a first push has an approved plan (the push asks);
#         - each command of .claude/ci-commands has passed on this content through run-once.sh;
#         - with no pull request open yet, its text is written (--text, else kc-pr/<branch>.md in the git folder, which a
#           session kept to its own worktree may not write) and passes check-pr-body.sh. A missing video is only
#           noted: it is recorded on the committed version.
#       What cannot be read (the remote, gh, the queue) is a problem too, never a pass. The text's body goes to
#       <text>.body, the file gh pr create reads.
#
# Exits 0, 1 with the problems, 2 on a usage error. Needs jq.
set -uo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer)/scripts

readonly CONTENT_GUARDS='guard-prose-rule.sh'
readonly VIDEO_PROBLEM='^no walkthrough video'

usage() { echo "usage: $(basename "$0") --transcript <file> [--dir <dir>] [--text <file>]" >&2; exit 2; }

problems=()

check_queue() {
  local queued status=0
  queued=$(bash "$scripts_dir/feedback-queue.sh" check --transcript "$transcript" --dir "$dir" 2>&1) || status=$?
  case "$status" in
    0) ;;
    1) problems+=("$queued") ;;
    *) problems+=("the queue cannot be read, so what is still asked for is not known: $queued") ;;
  esac
}

check_own_branch() {
  if [ -z "$branch" ] || [ "$branch" = "$default_branch_name" ]; then problems+=("the work is not on a branch of its own"); fi
}

check_default_branch_merged() {
  if ! GIT_TERMINAL_PROMPT=0 git -C "$dir" fetch -q origin 2>/dev/null; then problems+=("origin could not be fetched, so whether the default branch is merged in is not known"); return 0; fi
  [ -n "$default_ref" ] || return 0
  git -C "$dir" merge-base --is-ancestor "$default_ref" HEAD 2>/dev/null \
    || problems+=("$default_ref has commits this branch lacks: merge it in (git merge --autostash $default_ref) and run the checks on the result")
}

# Asks each guard about the commit as it would be made, as the hook would.
check_commit_guards() {
  local guard reason
  for guard in $CONTENT_GUARDS; do
    reason=$(get_guard_denial "$guard" "git add -A && git commit -m check" "$dir" "$transcript")
    [ -z "$reason" ] || problems+=("the commit would be refused: $reason")
  done
}

check_changed_files() {
  local lint_output private_terms
  lint_output=$(bash "$scripts_dir/lint-changed-files.sh" "$dir" "$base_commit" "$tree") || problems+=("the push would be refused, lint fails: $lint_output")
  private_terms=$(bash "$scripts_dir/guard-client-terms.sh" branch "$dir" "$tree") || problems+=("the push would be refused, private terms in a public repo: $private_terms")
}

# The push guard asks for a clean record of the content: the receipt of a first push is written from it. A first
# push also asks for an approved plan.
check_reviewed() {
  if [ "$remote_status" -eq "$NOT_ON_REMOTE" ]; then
    ! (cd "$dir" && bash "$scripts_dir/branch-skip.sh" check "$branch" "$dir") 2>/dev/null || return 0
    ! get_unapproved_files "$dir" "$transcript" "$base_commit^{tree}" "$tree" \
      || problems+=("the push would be refused: the plan is not approved ($unapproved_reason), and these files changed: $unapproved_files")
    [ "$(get_plan_value review "$dir" "$transcript")" != 0 ] || return 0
  elif [ "$remote_status" -ne 0 ]; then
    problems+=("the remote could not be read, so whether the branch was pushed is not known")
    return 0
  fi
  (cd "$dir" && bash "$scripts_dir/self-correct-record.sh" check "$tree" --clean) > /dev/null 2>&1 \
    || problems+=("the push would be refused: this content has no clean kc-process:self-correct record")
}

check_ci_commands() {
  local ci_command commands_file=$dir/.claude/ci-commands
  [ -f "$commands_file" ] || return 0
  while IFS= read -r ci_command || [ -n "$ci_command" ]; do
    case "$ci_command" in '' | '#'*) continue ;; esac
    (cd "$dir" && bash "$scripts_dir/run-once.sh" --passed bash -c "$ci_command") \
      || problems+=("not passed on this content: run-once.sh bash -c '$ci_command'")
  done < "$commands_file"
}

# Reads the remote and the open pull request count once, so the commands printed are the ones the checks read for.
read_remote_state() {
  remote_status=0
  is_branch_on_remote "$dir" "$branch" || remote_status=$?
  pull_request_count=$(cd "$dir" && gh pr list --head "$branch" --state open --json number --jq length 2>/dev/null) \
    || { pull_request_count=""; problems+=("gh could not say whether a pull request is open for this branch"); }
}

# Whether git add -A would take a file at this path: in the checkout, outside the git folder, not ignored.
is_in_commit() {
  local status=0
  case "$1" in "$(git -C "$dir" rev-parse --absolute-git-dir)"/*) return 1 ;; esac
  git -C "$dir" check-ignore -q -- "$1" 2>/dev/null || status=$?
  [ "$status" -eq 1 ]
}

# Sets video_note when the only thing the text lacks is the video.
check_pull_request_text() {
  local body_problem
  [ "$pull_request_count" = 0 ] || return 0
  if [ ! -s "$pull_request_text_file" ]; then problems+=("the pull request's text is not written: $pull_request_text_file (title, a blank line, the body); to keep it elsewhere, pass --text <file>"); return 0; fi
  if is_in_commit "$pull_request_text_file" || is_in_commit "$pull_request_text_file.body"; then problems+=("the pull request's text is where the commit would take it: $pull_request_text_file (keep it outside the checkout, as in a temporary folder)"); return 0; fi
  while IFS= read -r body_problem; do
    [ -n "$body_problem" ] || continue
    if grep -Eq "$VIDEO_PROBLEM" <<< "$body_problem"; then video_note="# Commit, record the video on that version, put it in the text, run ship.sh again, then go on."; continue; fi
    problems+=("the pull request's text: $body_problem")
  done < <(cd "$dir" && bash "$scripts_dir/check-pr-body.sh" check "$pull_request_text_file")
}

# Writes the text's body to a file of its own (check-pr-body.sh reads --body-file), then prints the commands left.
print_ship_commands() {
  [ -z "$video_note" ] || echo "$video_note"
  if [ "$(git -C "$dir" rev-parse 'HEAD^{tree}')" != "$tree" ]; then
    printf 'git add -A\ngit commit -F <message file>\n'
  fi
  # shellcheck disable=SC2016 # printed as a command: the new commit's SHA is known only when it runs
  [ "$pull_request_count" -gt 0 ] || printf 'bash %q/ready-receipt.sh write "$(git rev-parse HEAD)" --verdicts <graded checklist>\n' "$scripts_dir"
  if [ "$remote_status" -eq 0 ]; then echo "git push"; else printf 'git push -u %q %q\n' "$(get_push_remote "$dir" "$branch")" "$branch"; fi
  [ "$pull_request_count" -eq 0 ] || return 0
  tail -n +3 "$pull_request_text_file" > "$pull_request_text_file.body"
  printf 'gh pr create --title %q --body-file %q\n' "$(head -n 1 "$pull_request_text_file")" "$pull_request_text_file.body"
}

ship_when_ready() {
  local base_commit video_note="" remote_status pull_request_count
  base_commit=$(git -C "$dir" merge-base "${default_ref:-HEAD}" HEAD) || { echo "ship: no commit shared with $default_ref" >&2; return 2; }
  read_remote_state
  check_queue
  check_own_branch
  check_default_branch_merged
  check_commit_guards
  check_changed_files
  check_reviewed
  check_pull_request_text
  check_ci_commands
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "Not ready to ship (every problem is listed):"
    printf -- '- %s\n' "${problems[@]}"
    return 1
  fi
  print_ship_commands
}

dir=. transcript="" pull_request_text_file=""
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] || usage
  case "$1" in
    --dir) dir=$2 ;;
    --transcript) transcript=$2 ;;
    --text) pull_request_text_file=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[ -n "$transcript" ] || usage
command -v jq > /dev/null 2>&1 || { echo "ship: needs jq" >&2; exit 2; }
dir=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || { echo "ship: not a git checkout" >&2; exit 2; }
branch=$(git -C "$dir" symbolic-ref --short -q HEAD)
default_ref=$(get_default_branch_ref "$dir")
default_branch_name=${default_ref#origin/}
tree=$(cd "$dir" && bash "$reviewer_scripts/tree-hash.sh") || { echo "ship: the working tree's content could not be hashed" >&2; exit 2; }
case "$pull_request_text_file" in
  '') pull_request_text_file=$(git -C "$dir" rev-parse --path-format=absolute --git-path "kc-pr/$branch.md") ;;
  /*) ;;
  *) pull_request_text_file=$PWD/$pull_request_text_file ;;
esac
ship_when_ready

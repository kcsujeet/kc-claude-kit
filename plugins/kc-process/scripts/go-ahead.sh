#!/usr/bin/env bash
# The person looks once and says yes once (kc-process:do-a-task step 4). Everything that could stop the commit, the
# push or the pull request is checked before they look, so no problem turns up after their yes; and their one yes
# covers all of those steps. A merge is never one of them: it keeps its own approval.
#
#   go-ahead.sh show [--dir <dir>] [--transcript <file>]
#       Before the change is shown. Prints each problem and exits 1 ("not ready to show"), or notes the content as
#       shown, prints what changed and the pull request's text, and exits 0. It checks that:
#         - the work is on a branch of its own, and the default branch (fetched) is merged in;
#         - the commit guards that judge the content (CONTENT_GUARDS) would let it through, with everything in it staged.
#           guard-publish-noise.sh and guard-unchecked-claim.sh read the commit's message, so they speak at the commit;
#         - the changed files pass the repo's lint, and a public repo's change names no private term, as the push asks;
#         - the content has a clean kc-process:self-correct record, and a first push has an approved plan (the push asks);
#         - each command of .claude/ci-commands has passed on this content through run-once.sh;
#         - with no pull request open yet, its text is written (kc-pr/<branch>.md in the git folder) and passes
#           check-pr-body.sh. A missing video is only noted: it is recorded after the yes, on the final version.
#       What cannot be read (the remote, gh) is a problem too, never a pass.
#   go-ahead.sh ship --words "<their words>" --transcript <file> [--dir <dir>]
#       After their yes. Refused unless the words are the whole of a message the person typed after the change was shown,
#       they say yes, and the content is still what they saw. Prints the commands left, one per line and in order
#       (commit, receipt, push, pull request). Run them in one call, each as its own command: every guard still reads
#       each. The text's body goes to <text>.body, the file gh pr create reads.
#
# Exits 0, 1 with the problems, 2 on a usage error. Needs jq.
set -uo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer)/scripts

readonly CONTENT_GUARDS='guard-prose-rule.sh'
readonly VIDEO_PROBLEM='^no walkthrough video'
readonly YES_WORDS='(^|[^a-z])(yes|yep|yeah|go|ok|okay|approved?|lgtm|good|great|perfect|ship|commit|push|proceed|right)([^a-z]|$)'
# A yes with a condition or a change in it is not a yes to what was shown.
readonly NOT_YES_WORDS="(^|[^a-z])(no|not|don.?t|wait|hold|stop|but|except|instead|change|fix|first|until|unless|if)([^a-z]|$)|\\?"

usage() { echo "usage: $(basename "$0") show [--dir <dir>] [--transcript <file>] | ship --words \"<their words>\" --transcript <file> [--dir <dir>]" >&2; exit 2; }

problems=()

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
  local remote_status=0
  is_branch_on_remote "$dir" "$branch" || remote_status=$?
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

# count_open_pull_requests: how many pull requests are open for the branch; fails when gh cannot say.
count_open_pull_requests() { (cd "$dir" && gh pr list --head "$branch" --state open --json number --jq length) 2>/dev/null; }

# Sets video_note when the only thing the text lacks is the video.
check_pull_request_text() {
  local pull_request_count body_problem
  pull_request_count=$(count_open_pull_requests) || { problems+=("gh could not say whether a pull request is open for this branch"); return 0; }
  [ "$pull_request_count" -eq 0 ] || return 0
  if [ ! -s "$pull_request_text_file" ]; then problems+=("the pull request's text is not written: $pull_request_text_file (title, a blank line, the body)"); return 0; fi
  while IFS= read -r body_problem; do
    [ -n "$body_problem" ] || continue
    if grep -Eq "$VIDEO_PROBLEM" <<< "$body_problem"; then video_note="After their yes: record the video on this version, and put it in the text."; continue; fi
    problems+=("the pull request's text: $body_problem")
  done < <(cd "$dir" && bash "$scripts_dir/check-pr-body.sh" check "$pull_request_text_file")
}

print_shown_change() {
  echo "Ready to show. Nothing is open, and one yes covers the commit, the push and the pull request."
  [ -z "$video_note" ] || echo "$video_note"
  echo
  git -C "$dir" diff --stat "$base_commit" "$tree"
  echo
  [ ! -s "$pull_request_text_file" ] || cat "$pull_request_text_file"
}

show_change_when_ready() {
  local base_commit video_note=""
  base_commit=$(git -C "$dir" merge-base "${default_ref:-HEAD}" HEAD) || { echo "go-ahead: no commit shared with $default_ref" >&2; return 2; }
  check_own_branch
  check_default_branch_merged
  check_commit_guards
  check_changed_files
  check_reviewed
  check_pull_request_text
  check_ci_commands
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "Not ready to show the person (every problem is listed):"
    printf -- '- %s\n' "${problems[@]}"
    return 1
  fi
  mkdir -p "$(dirname "$shown_file")"
  printf '%s %s\n' "$tree" "$(date -u +%s)" > "$shown_file"
  print_shown_change
}

# check_go_ahead: succeeds when the person's words are a plain yes to this very content; says why when they are not.
check_go_ahead() {
  local shown_tree="" shown_at=0 normalized_answer
  [ ! -f "$shown_file" ] || read -r shown_tree shown_at < "$shown_file"
  if [ -z "$shown_tree" ]; then echo "go-ahead: the change was not shown yet: run go-ahead.sh show first"; return 1; fi
  if [ "$shown_tree" != "$tree" ]; then echo "go-ahead: the content changed since the person saw it: run go-ahead.sh show again and ask again"; return 1; fi
  if [ ! -r "$transcript" ]; then echo "go-ahead: the session's transcript cannot be read, so their yes cannot be found: ${transcript:-no --transcript given}"; return 1; fi
  if ! bash "$scripts_dir/feedback-ledger.sh" typed-reply "$transcript" "$answer" --since "$shown_at" 2>/dev/null; then echo "go-ahead: \"$answer\" is not the whole of a message the person typed after the change was shown: quote their words, never write them"; return 1; fi
  normalized_answer=$(printf '%s' "$answer" | tr '[:upper:]\n\t' '[:lower:]  ' | sed -E 's/ +/ /g; s/^ //; s/ $//')
  if ! grep -Eq "$YES_WORDS" <<< "$normalized_answer" || grep -Eq "$NOT_YES_WORDS" <<< "$normalized_answer"; then echo "go-ahead: \"$answer\" is not a plain yes: do what it asks, then show the change again"; return 1; fi
}

# Writes the text's body to a file of its own (check-pr-body.sh reads --body-file), then prints the commands left.
prepare_ship_commands() {
  local remote_status=0 pull_request_count
  check_go_ahead || return 1
  is_branch_on_remote "$dir" "$branch" || remote_status=$?
  if [ "$remote_status" -ne 0 ] && [ "$remote_status" -ne "$NOT_ON_REMOTE" ]; then echo "go-ahead: the remote could not be read, so what is left to push is not known: try again"; return 1; fi
  pull_request_count=$(count_open_pull_requests) || { echo "go-ahead: gh could not say whether a pull request is open for this branch: try again"; return 1; }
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

[ "$#" -ge 1 ] || usage
action=$1
shift
dir=. transcript="" answer=""
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] || usage
  case "$1" in
    --dir) dir=$2 ;;
    --transcript) transcript=$2 ;;
    --words) answer=$2 ;;
    *) usage ;;
  esac
  shift 2
done
command -v jq > /dev/null 2>&1 || { echo "go-ahead: needs jq" >&2; exit 2; }
dir=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) || { echo "go-ahead: not a git checkout" >&2; exit 2; }
branch=$(git -C "$dir" symbolic-ref --short -q HEAD)
default_ref=$(get_default_branch_ref "$dir")
default_branch_name=${default_ref#origin/}
tree=$(cd "$dir" && bash "$reviewer_scripts/tree-hash.sh") || { echo "go-ahead: the working tree's content could not be hashed" >&2; exit 2; }
shown_file=$(git -C "$dir" rev-parse --path-format=absolute --git-path "kc-go-ahead/${branch:-detached}")
pull_request_text_file=$(git -C "$dir" rev-parse --path-format=absolute --git-path "kc-pr/$branch.md")
case "$action" in
  show) show_change_when_ready ;;
  ship) prepare_ship_commands ;;
  *) usage ;;
esac

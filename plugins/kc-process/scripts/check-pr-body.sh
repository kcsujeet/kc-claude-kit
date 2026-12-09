#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted text holds literal Markdown backticks, not expansions
# Holds kc-process:ready-for-human-review §H10 (a PR description that reads in under a minute) as a
# check, run before a description goes out. Two ways in:
#
#   check-pr-body.sh check <body-file>   prints one line per problem; exits 1 when there is any
#   check-pr-body.sh                     PreToolUse hook for Bash: reads the payload on stdin and
#                                        denies `gh pr create` or `gh pr edit` whose --body-file
#                                        (-F) fails the check
#
# A problem is:
#   - more bullets than the cap (KC_PR_BODY_MAX_BULLETS, default 15): the reader skims past them
#   - a list of file paths (3 or more bullets that open with a path): the diff already lists files
#   - a code block restating the diff (a `diff` block, a block in a source language, or lines
#     starting with + or -); a shell or text block of commands to run for testing is fine
#   - an essay section: a heading on risk, why it is safe, rationale or background
#   - a pull request listed under a Dependencies or Merge order heading that is already merged
#     (asked of gh; skipped when gh is missing or cannot answer)
#   - no walkthrough video (§H9) when the branch changes a file people see rendered (markup, a
#     component or a stylesheet, tests and stories aside, against the default branch's merge base):
#     a link to an mp4, mov or webm file, a <video> tag, or a GitHub user-attachments URL on a line
#     of its own or as a plain link (how GitHub shows an uploaded video; an image is `![alt](url)`
#     and does not count). A branch with no such file needs no video. Passes when the receipt of the
#     checked repo's HEAD holds `no-video=<the person's words>` (ready-receipt.sh write <sha> --no-video),
#     or, in hook mode, the branch's approved plan says `video skip` (process-plan.sh), or the command
#     carries KC_NO_VIDEO=1 and a message the person typed on the branch says "approve no video"
#     (user_approved), which needs no receipt and so no finished review
#
# A hook never blocks what it can't read: no jq, an inline --body, a missing file exits 0.
# Hook schema: https://code.claude.com/docs/en/hooks
set -u

max_bullets=${KC_PR_BODY_MAX_BULLETS:-15}
readonly PATH_TOKEN='`?[A-Za-z0-9_.@-]*/[A-Za-z0-9_./@-]*\.[A-Za-z0-9]+`?'
readonly SOURCE_FENCE='^[[:space:]]*```[[:space:]]*(diff|patch|rb|ruby|ts|tsx|js|jsx|javascript|typescript|py|python|go|java|kt|kotlin|swift|php|cs|rs|rust|erb|css|scss|html|vue|svelte)[[:space:]]*$'
readonly ESSAY_HEADING='^#{1,6}[[:space:]]+.*([Rr]isks?|[Ww]hy (it|this).{0,4}safe|[Ww]hy safe|[Ss]afety|[Rr]ationale|[Bb]ackground)'
readonly VIDEO_EVIDENCE='\.(mp4|mov|webm)([^A-Za-z0-9]|$)|<video|^[[:space:]]*https://github\.com/user-attachments/(assets|files)/[^[:space:]]+[[:space:]]*$|(^|[^!])\[[^]]*\]\(https://github\.com/user-attachments/'
# A file people see rendered: markup, a component or a stylesheet. Tests and stories are not shipped UI.
readonly RENDERED_UI_PATHS='\.(jsx|tsx|vue|svelte|astro|html|erb|haml|slim|css|scss|sass|less|styl)$'
readonly NOT_SHIPPED_PATHS='(^|/)(tests?|specs?|__tests__|e2e|fixtures?)/|\.(test|spec|stories)\.[A-Za-z0-9]+$'
readonly NO_VIDEO_TOKEN='KC_NO_VIDEO=1'
readonly NO_VIDEO_PHRASE='approve no video'
SCRIPTS_DIR=$(cd "$(dirname "$0")" && pwd)
readonly SCRIPTS_DIR
# shellcheck source=lib/hook-input.sh
. "$SCRIPTS_DIR/lib/hook-input.sh"

# changes_rendered_ui <dir>: succeeds when the branch checked out at <dir> changes a file people see
# rendered, from its merge base with the default branch. No default branch or no merge base: nothing
# to compare, so no.
changes_rendered_ui() {
  local base merge_base changed
  base=$(get_default_branch_ref "$1")
  [ -n "$base" ] || return 1
  merge_base=$(git -C "$1" merge-base "$base" HEAD 2>/dev/null) || return 1
  changed=$(git -C "$1" diff --name-only "$merge_base" HEAD 2>/dev/null) || return 1
  grep -E "$RENDERED_UI_PATHS" <<< "$changed" | grep -Evq "$NOT_SHIPPED_PATHS"
}

# has_recorded_no_video <dir>: succeeds when the receipt of the repo at <dir>, for its HEAD, holds the
# person's no to a video, or the branch's approved plan skips it (process-plan.sh video skip), or the
# command carries the no-video token and the person typed its phrase on the branch (both hook mode, which
# has the session transcript).
has_recorded_no_video() {
  local head_sha receipt planned_video
  if [ "${has_no_video_token:-false}" = true ] && user_approved "${session_transcript:-}" "$NO_VIDEO_PHRASE" "$1"; then return 0; fi
  planned_video=$(get_plan_value video "$1" "${session_transcript:-}")
  [ "$planned_video" != skip ] || return 0
  head_sha=$(git -C "$1" rev-parse -q --verify HEAD 2>/dev/null) || return 1
  receipt=$(cd "$1" && bash "$SCRIPTS_DIR/ready-receipt.sh" check "$head_sha" 2>/dev/null) || return 1
  grep -q '^no-video=.' <<< "$receipt"
}

# check_body <file> <repo dir>: prints the problems, one per line.
check_body() {
  local body_file=$1 repo_dir=$2 bullet_count path_bullets
  bullet_count=$(grep -cE '^[[:space:]]*[-*+][[:space:]]' "$body_file" || true)
  if [ "$bullet_count" -gt "$max_bullets" ]; then
    echo "$bullet_count bullets (cap $max_bullets): keep what changed and why, how to test, the evidence"
  fi

  path_bullets=$(grep -cE "^[[:space:]]*[-*+][[:space:]]+(\[[ xX]\][[:space:]]+)?$PATH_TOKEN([[:space:]:,]|$)" "$body_file" || true)
  if [ "$path_bullets" -ge 3 ]; then
    echo "a list of $path_bullets file paths: the diff lists the files; say what changed in words"
  fi

  awk -v source_fence="$SOURCE_FENCE" '
    /^[[:space:]]*```/ {
      if (!in_block) { in_block = 1; start = FNR; source = ($0 ~ source_fence); diff_lines = 0; next }
      if (source || diff_lines > 0) printf "a code block at line %d restates the diff: describe the change, the diff shows the code\n", start
      in_block = 0; next
    }
    in_block && /^[+-][^+-]/ { diff_lines++ }
  ' "$body_file"

  grep -nE "$ESSAY_HEADING" "$body_file" | while IFS=: read -r line_number heading; do
    echo "an essay section at line $line_number (\"$heading\"): drop it; a real risk is one line under what changed"
  done

  check_merged_dependencies "$body_file"

  if changes_rendered_ui "$repo_dir" && ! grep -Eiq "$VIDEO_EVIDENCE" "$body_file" && ! has_recorded_no_video "$repo_dir"; then
    echo 'no walkthrough video for a change people see: record one and attach it with gh pr edit <n> --attach <file> (§H9); only a no from the person skips it: recorded with ready-receipt.sh write <sha> --no-video "<their words>", or, when a message they typed on this branch says "approve no video", the command prefixed with KC_NO_VIDEO=1 (the token without those words stays blocked)'
  fi
}

# check_merged_dependencies <file>: a PR under a Dependencies or Merge order heading that gh says
# is merged is no dependency.
# One gh call per listed pull request, one after another, inside the hook's timeout: check at most this many.
readonly MAX_DEPENDENCY_LOOKUPS=5
check_merged_dependencies() {
  local body_file=$1 reference state
  command -v gh >/dev/null 2>&1 || return 0
  awk '
    /^#{1,6}[[:space:]]/ { in_dependencies = ($0 ~ /[Dd]ependenc|[Mm]erge order|[Dd]epends on/); next }
    /^\*\*[^*]*([Dd]ependenc|[Mm]erge order|[Dd]epends on)/ { in_dependencies = 1 }
    in_dependencies { print }
  ' "$body_file" \
    | grep -oE 'https://github\.com/[^/[:space:]]+/[^/[:space:]]+/pull/[0-9]+|#[0-9]+' \
    | sort -u \
    | head -n "$MAX_DEPENDENCY_LOOKUPS" \
    | while IFS= read -r reference; do
        state=$(gh pr view "${reference#\#}" --json state --jq .state 2>/dev/null) || continue
        [ "$state" = MERGED ] && echo "$reference is listed as a dependency but is already merged: drop it"
      done
}

if [ "${1:-}" = check ]; then
  [ "$#" -eq 2 ] && [ -r "$2" ] || { echo "usage: check-pr-body.sh check <body-file>" >&2; exit 2; }
  problems=$(check_body "$2" .)
  [ -z "$problems" ] && exit 0
  printf '%s\n' "$problems"
  exit 1
fi

# Hook mode.
# check_pr_segment <segment> <dir>: one shell segment of the command, run in <dir> (the session's folder,
# or the folder a `cd` before it moved to). A `gh pr create` or `gh pr edit` with a --body-file is checked
# against the repo it runs in; fails (and prints the deny) on the first description with a problem.
# shellcheck disable=SC2329 # walk_segments calls check_pr_segment by name
check_pr_segment() {
  local segment=$1 dir=$2 body_file problems
  printf '%s' "$segment" | grep -Eq 'gh[[:space:]]+pr[[:space:]]+(create|edit)([[:space:]]|$)' || return 0
  body_file=$(printf '%s\n' "$segment" | tr ' ' '\n' | awk '
    take { gsub(/^["\047]|["\047]$/, ""); print; exit }
    /^(--body-file|-F)$/ { take = 1; next }
    /^--body-file=/ { sub(/^--body-file=/, ""); gsub(/^["\047]|["\047]$/, ""); print; exit }')
  [ -n "$body_file" ] || return 0
  case "$body_file" in /*) ;; *) body_file="$dir/$body_file" ;; esac
  [ -f "$body_file" ] || return 0
  problems=$(check_body "$body_file" "$dir")
  [ -n "$problems" ] || return 0
  print_pretooluse_deny "Blocked by the kc-process plugin: the PR description fails kc-process:ready-for-human-review §H10 (it should read in under a minute): $(printf '%s' "$problems" | tr '\n' ';' | sed 's/;$//; s/;/; /g'). Fix $body_file, read it, then run the command again."
  return 1
}

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
command_text=$(printf '%s' "$payload" | jq -r '.tool_input.command // empty' 2>/dev/null) || exit 0
printf '%s' "$command_text" | grep -Eq 'gh[[:space:]]+pr[[:space:]]+(create|edit)([[:space:]]|$)' || exit 0
working_dir=$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)
session_transcript=$(printf '%s' "$payload" | jq -r '.transcript_path // empty' 2>/dev/null)
has_no_video_token=false
case "$command_text" in *"$NO_VIDEO_TOKEN"*) has_no_video_token=true ;; esac
walk_segments "$command_text" "${working_dir:-$PWD}" check_pr_segment || true
exit 0

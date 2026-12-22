# shellcheck shell=bash
# shellcheck disable=SC2034 # read by the scripts that source this file
# What git says about a change, read one way by every script that asks. Sourced, never executed.

# A changed line that only sets a version: a JSON or TOML key, or a constant, holding a quoted value.
readonly VERSION_LINE='^[-+][[:space:]]*"?(version|VERSION)"?[[:space:]]*[:=][[:space:]]*"[^"]*",?[[:space:]]*$'

# get_push_remote <dir> <branch>: the remote the branch pushes to, as git picks it.
get_push_remote() {
  git -C "$1" config "branch.$2.pushRemote" 2>/dev/null || git -C "$1" config "branch.$2.remote" 2>/dev/null || echo origin
}

# is_branch_on_remote <dir> <branch>: succeeds when the branch is on the remote it pushes to (git ls-remote). Returns
# NOT_ON_REMOTE when it is not there, and another status when that cannot be read (no remote, no network), for a caller
# that must treat the two apart.
readonly NOT_ON_REMOTE=2
is_branch_on_remote() {
  GIT_TERMINAL_PROMPT=0 git -C "$1" ls-remote --exit-code --heads "$(get_push_remote "$1" "$2")" "refs/heads/$2" >/dev/null 2>&1
}

# get_merge_bases <base ref> <head then>: "<merge base then> <merge base now>"; fails when git cannot tell.
get_merge_bases() {
  local then_base now_base
  [ -n "$1" ] && [ "$1" != - ] && [ "$2" != - ] || return 1
  then_base=$(git merge-base "$1" "$2" 2>/dev/null) && now_base=$(git merge-base "$1" HEAD 2>/dev/null) || return 1
  echo "$then_base $now_base"
}

# The +/- lines of one file's diff between two contents. The path is read from the repository root, so these work
# from any folder.
list_diff_lines() { git diff --no-ext-diff -U0 "$1" "$2" -- ":(top,literal)$3" | awk '/^diff /{ body = 0 } /^@@/ { body = 1; next } body && /^[-+]/'; }

# "<old mode> <new mode> <old blob> <new blob> <status>" of one file between two contents, or nothing.
get_raw_change() { git diff --raw --no-abbrev --no-renames "$1" "$2" -- ":(top,literal)$3" | cut -f1; }

# list_own_changed_files <tree then> <tree now> <base ref> <head then>: the files the branch itself edited between
# the two contents: a file differing between them whose branch-side change (its +/- lines against the merge base of
# the base ref and the head, then and now) differs, in lines or file modes; in blobs when neither has lines (a
# binary or empty file). A merge of the base changes files the base changed, and those are
# not edits. Without the base ref or head, or a merge base, every file that differs is listed.
list_own_changed_files() {
  local then_tree=$1 now_tree=$2 bases changed_file then_lines now_lines then_raw now_raw
  bases=$(get_merge_bases "$3" "$4" || true)
  while IFS= read -r changed_file; do
    [ -n "$changed_file" ] || continue
    if [ -n "$bases" ]; then
      then_lines=$(list_diff_lines "${bases% *}" "$then_tree" "$changed_file")
      now_lines=$(list_diff_lines "${bases#* }" "$now_tree" "$changed_file")
      if [ "$then_lines" = "$now_lines" ]; then
        then_raw=$(get_raw_change "${bases% *}" "$then_tree" "$changed_file")
        now_raw=$(get_raw_change "${bases#* }" "$now_tree" "$changed_file")
        # With lines that match, only the modes are left to compare: a merge of the base moves the blobs.
        [ -z "$then_lines" ] || { then_raw=$(cut -d ' ' -f 1,2 <<< "$then_raw"); now_raw=$(cut -d ' ' -f 1,2 <<< "$now_raw"); }
        [ "$then_raw" != "$now_raw" ] || continue
      fi
    fi
    printf '%s\n' "$changed_file"
  done < <(git -c core.quotePath=false diff --name-only "$then_tree" "$now_tree")
}

# count_own_added_lines <tree then> <tree now> <base ref> <head then> < files: the lines the branch added to those
# files since "then": its added lines now that it did not already add then.
count_own_added_lines() {
  local then_tree=$1 now_tree=$2 bases changed_file
  bases=$(get_merge_bases "$3" "$4" || true)
  while IFS= read -r changed_file; do
    [ -n "$changed_file" ] || continue
    if [ -n "$bases" ]; then
      awk 'FILENAME == ARGV[1] { seen[$0]++; next } !/^\+/ { next } seen[$0] > 0 { seen[$0]--; next } { print }' \
        <(list_diff_lines "${bases% *}" "$then_tree" "$changed_file") <(list_diff_lines "${bases#* }" "$now_tree" "$changed_file")
    else
      list_diff_lines "$then_tree" "$now_tree" "$changed_file" | grep '^+' || true
    fi
  done | grep -c '' || true
}

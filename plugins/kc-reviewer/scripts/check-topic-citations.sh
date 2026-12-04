#!/usr/bin/env bash
# Checks the citations in review topic output against the head under review: every citation shaped
# `path:line@sha` or `path:Lline@sha` must carry a sha that is a prefix of the head sha, and its
# line must exist in that file at the head (`git show <head>:<path>`). A citation with an older
# sha, or a line past the end of the file, was read from another commit or never read, so the
# finding it backs is not evidence.
#
# Usage: check-topic-citations.sh [--tree <tree-hash>] <head-sha> <repo-root> <topic-output-file>...
#
#   --tree   A review of the working tree (gather-review.sh --worktree, meta.env MODE=worktree and
#            TREE=<hash>) read content that HEAD does not hold yet. Each citation still carries the
#            head's sha, but its path and line are checked in that tree, so a file the change adds,
#            moves or lengthens before it is committed is found.
#
# Prints one line per bad citation (`<file>: <citation>: <problem>`) and exits 1 when there is
# any, 0 when every citation holds (or there are none), 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
content_tree=""
if [ "${1:-}" = "--tree" ]; then
  [ "$#" -ge 2 ] || { echo "$script_name: --tree needs a tree hash" >&2; exit 2; }
  content_tree=$2
  shift 2
fi
[ "$#" -ge 3 ] || { echo "usage: $script_name [--tree <tree-hash>] <head-sha> <repo-root> <topic-output-file>..." >&2; exit 2; }
head_sha=$1
repo_root=$2
shift 2
head_full=$(git -C "$repo_root" rev-parse --verify --quiet "$head_sha^{commit}") || { echo "$script_name: $head_sha is not a commit in $repo_root" >&2; exit 2; }
# Where a cited path and line are looked up: the head commit, or the reviewed working tree.
content_ref=$head_full
content_name="the head"
if [ -n "$content_tree" ]; then
  content_ref=$(git -C "$repo_root" rev-parse --verify --quiet "$content_tree^{tree}") || { echo "$script_name: $content_tree is not a tree in $repo_root" >&2; exit 2; }
  content_name="the reviewed working tree"
fi

problem_count=0
short_sha_chars=7
for output_file in "$@"; do
  [ -r "$output_file" ] || { echo "$script_name: cannot read $output_file" >&2; exit 2; }
  while IFS= read -r citation; do
    [ -n "$citation" ] || continue
    cited_path=${citation%:*}
    rest=${citation##*:}
    cited_line=${rest%%@*}
    cited_line=${cited_line#L}
    cited_sha=${rest##*@}
    problem_text=""
    case "$head_full" in
      "$cited_sha"*) ;;
      *) problem_text="sha $cited_sha is not the head ${head_full:0:short_sha_chars}: re-read the file at the head and cite that" ;;
    esac
    if [ -z "$problem_text" ]; then
      line_count=$(git -C "$repo_root" show "$content_ref:$cited_path" 2>/dev/null | grep -c '' || true)
      if ! git -C "$repo_root" cat-file -e "$content_ref:$cited_path" 2>/dev/null; then
        problem_text="$cited_path does not exist at $content_name"
      elif [ "$cited_line" -lt 1 ] || [ "$cited_line" -gt "$line_count" ]; then
        problem_text="line $cited_line is not in $cited_path at $content_name (it has $line_count)"
      fi
    fi
    if [ -n "$problem_text" ]; then
      printf '%s: %s: %s\n' "$output_file" "$citation" "$problem_text"
      problem_count=$((problem_count + 1))
    fi
  done <<EOF
$(grep -Eo '[A-Za-z0-9_./-]+:L?[0-9]+@[0-9a-fA-F]{4,40}' "$output_file" | sort -u)
EOF
done
[ "$problem_count" -eq 0 ]

# shellcheck shell=bash
# The one lookup of a repository's default branch. Sourced, never executed.

# get_default_branch_ref <folder>: the default branch of the repository in the folder as a ref that exists
# (origin/HEAD's target, else origin/main, origin/master, main, master), or nothing. The remote branch comes first, so
# a local commit on main is a change against origin/main.
get_default_branch_ref() {
  local dir=$1 remote_default candidate
  remote_default=$(git -C "$dir" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null) || remote_default=""
  for candidate in $remote_default origin/main origin/master main master; do
    git -C "$dir" rev-parse -q --verify "$candidate^{commit}" >/dev/null 2>&1 && { printf '%s' "$candidate"; return; }
  done
}

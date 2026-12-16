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

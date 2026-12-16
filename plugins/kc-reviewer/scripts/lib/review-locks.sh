# shellcheck shell=bash
# Which review rounds hold a repo still. Every round's lock is registered in one folder, so it is found wherever the round
# folder itself is. Sourced by review-lock.sh, guard-review-walk.sh and report-locked-change.sh, never executed.

# get_lock_registry: the folder with one file per open round, each holding the path of that round's lock.
get_lock_registry() { echo "${KC_REVIEW_LOCK_ROOT:-$HOME/.claude/kc-review-locks}"; }

# register_lock <lock file>: adds the round, and drops the rounds whose lock is gone. Fails when it cannot be written.
register_lock() {
  local registry entry
  registry=$(get_lock_registry)
  mkdir -p "$registry" || return 1
  for entry in "$registry"/*.lock-path; do
    [ -e "$entry" ] || continue
    [ -f "$(cat "$entry")" ] || rm -f "$entry"
  done
  printf '%s\n' "$1" > "$registry/$(printf '%s' "$1" | git hash-object --stdin).lock-path"
}

# list_locks: prints the lock file of each open round; one that was lifted (the file is gone) is left out.
list_locks() {
  local entry lock_file
  for entry in "$(get_lock_registry)"/*.lock-path; do
    [ -f "$entry" ] || continue
    lock_file=$(cat "$entry")
    [ ! -f "$lock_file" ] || printf '%s\n' "$lock_file"
  done
}

# get_lock_value <lock file> <repo|tree>: what the lock says.
get_lock_value() { sed -n "s/^$2=//p" "$1" | head -n 1; }

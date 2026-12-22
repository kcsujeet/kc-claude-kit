# shellcheck shell=bash
# Where a branch's look-back ledger is kept, for the shape guard here and kc-process's scripts. Sourced, never executed.

# get_ledger_dir <repo> <branch>: the branch's ledger folder.
get_ledger_dir() {
  [ -z "${KC_LEDGER_DIR:-}" ] || { printf '%s\n' "$KC_LEDGER_DIR"; return 0; }
  printf '%s/kc-ledger/%s\n' "$(git -C "$1" rev-parse --absolute-git-dir)" "${2//\//-}"
}

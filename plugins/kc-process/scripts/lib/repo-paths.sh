# shellcheck shell=bash
# Where an edited file's repo is, and where a branch keeps its look-back ledger. Sourced, never executed.

# get_existing_folder <path>: prints the nearest folder of <path> that exists (a new file's folder may not).
get_existing_folder() {
  local folder
  folder=$(dirname "$1")
  while [ ! -d "$folder" ] && [ "$folder" != / ]; do folder=$(dirname "$folder"); done
  printf '%s\n' "$folder"
}

# get_ledger_dir <repo> <branch>: prints the branch's ledger folder, $KC_LEDGER_DIR or
# <git dir>/kc-ledger/<branch, with / as ->.
get_ledger_dir() {
  [ -z "${KC_LEDGER_DIR:-}" ] || { printf '%s\n' "$KC_LEDGER_DIR"; return 0; }
  printf '%s/kc-ledger/%s\n' "$(git -C "$1" rev-parse --absolute-git-dir)" "${2//\//-}"
}

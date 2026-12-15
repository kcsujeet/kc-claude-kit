# shellcheck shell=bash
# Where an edited file's repo is. Sourced, never executed.

# get_existing_folder <path>: prints the nearest folder of <path> that exists (a new file's folder may not).
get_existing_folder() {
  local folder
  folder=$(dirname "$1")
  while [ ! -d "$folder" ] && [ "$folder" != / ]; do folder=$(dirname "$folder"); done
  printf '%s\n' "$folder"
}


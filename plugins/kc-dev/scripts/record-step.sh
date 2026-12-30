#!/usr/bin/env bash
# record-step.sh <reviewed|tried> <folder> <head sha> <branch> < paths: notes that a step was done for those files at
# that commit, one line `<sha><TAB><branch><TAB><path>` each, in the folder records-folder.sh names.
# hooks/guard-commands.sh reads it before a pull request is opened. Exits 1 when <folder> does not have the commit.
set -euo pipefail

[ "$#" -eq 4 ] || { echo "usage: record-step.sh <reviewed|tried> <folder> <head sha> <branch> < paths" >&2; exit 2; }
if ! records=$(bash "$(dirname "$0")/records-folder.sh" "$2") || ! git -C "$2" cat-file -e "$3^{commit}" 2> /dev/null; then
  echo "record-step.sh: not recorded: $2 does not have commit $3; run it from the repo that was reviewed or tried" >&2
  exit 1
fi
mkdir -p "$records"
while IFS= read -r path; do
  [ -z "$path" ] || printf '%s\t%s\t%s\n' "$3" "$4" "$path"
done >> "$records/$1"

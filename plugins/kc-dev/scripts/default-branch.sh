#!/usr/bin/env bash
# default-branch.sh [<repo folder>]: prints the branch a change is compared with, such as origin/main.
# It is the one origin names as its default; a clone that does not record it falls back to main, then master.
# Exits 1 and prints nothing when there is none.
set -u
cd "${1:-.}" || exit 1
named_by_origin=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2> /dev/null)
# The branch origin names can be gone after a rename, so it is checked like the others.
for candidate in $named_by_origin origin/main origin/master main master; do
  if git rev-parse --verify --quiet "$candidate" > /dev/null; then
    echo "$candidate"
    exit 0
  fi
done
exit 1

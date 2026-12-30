#!/usr/bin/env bash
# records-folder.sh <folder>: prints the folder that holds the repo's step records, <git common dir>/kc-dev, so every
# worktree of a repo reads the same ones. Exits 1 when <folder> is in no repo.
set -u
common_dir=$(cd "${1:-/nonexistent}" 2> /dev/null && cd "$(git rev-parse --git-common-dir 2> /dev/null || echo /nonexistent)" 2> /dev/null && pwd) || exit 1
echo "$common_dir/kc-dev"

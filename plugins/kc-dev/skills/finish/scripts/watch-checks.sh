#!/usr/bin/env bash
# Waits for a pull request's checks to finish and prints each one's result and time, so whoever pushed reads them
# without being told that they are done. Run it in the background right after a push.
#
# Usage: watch-checks.sh <pr number or url> [--repo <owner/name>]
#
# `gh pr checks --watch` alone is not enough right after a push: it gives up when no check has started yet, stops
# before a check that starts late, and does not print how long each one took.
#
# Prints one line per check: <result> <seconds> <name>. Exits 0 when none failed, 1 when one did, and 2 on a usage
# error, when no check ever started, or when some still run after the last look. A skipped check did not fail.
# KC_CHECKS_WAIT is the pause between two looks in seconds (20), KC_CHECKS_LOOKS the number of looks (180).
set -euo pipefail

script_name=$(basename "$0")
usage() { echo "usage: $script_name <pr number or url> [--repo <owner/name>]" >&2; exit 2; }
[ "$#" -ge 1 ] || usage
pull_request=$1
shift
repo_args=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo) [ "$#" -ge 2 ] || usage; repo_args=(--repo "$2"); shift 2 ;;
    *) usage ;;
  esac
done

looks=${KC_CHECKS_LOOKS:-180}
finished_looks=0
checks=""
for ((look = 1; look <= looks; look++)); do
  # gh exits non-zero while a check runs or has failed, and still prints them; before the first one starts it prints none.
  checks=$(gh pr checks "$pull_request" ${repo_args[@]+"${repo_args[@]}"} --json bucket,name,startedAt,completedAt 2> /dev/null || true)
  if jq -e 'length > 0 and all(.[]; .bucket != "pending")' > /dev/null 2>&1 <<< "$checks"; then
    finished_looks=$((finished_looks + 1))
  else
    finished_looks=0
  fi
  # Checks start at different moments, so two looks in a row have to find nothing running.
  [ "$finished_looks" -lt 2 ] || break
  [ "$look" -eq "$looks" ] || sleep "${KC_CHECKS_WAIT:-20}"
done

if ! jq -e 'length > 0' > /dev/null 2>&1 <<< "$checks"; then
  echo "$script_name: no check started on $pull_request, or GitHub could not be read (gh auth status)" >&2
  exit 2
fi
# A check that never ran has no times, or ones in the year 1.
jq -r '.[]
  | (try ((.completedAt | fromdate) - (.startedAt | fromdate)) catch null) as $seconds
  | [.bucket, (if $seconds == null or $seconds < 0 then "-" else "\($seconds)s" end), .name] | @tsv' <<< "$checks"
if [ "$finished_looks" -lt 2 ]; then
  echo "$script_name: gave up waiting; some checks may still run" >&2
  exit 2
fi
jq -e 'all(.[]; .bucket != "fail" and .bucket != "cancel")' > /dev/null <<< "$checks"

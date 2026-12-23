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
# error, when no check starts, when GitHub refuses three looks in a row (with its message), or when some still run
# after the last look. A skipped check did not fail.
# KC_CHECKS_WAIT is the pause between two looks in seconds (20), KC_CHECKS_LOOKS the number of looks (180), and
# KC_CHECKS_START_LOOKS how many of them may find no check at all (15).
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

readonly MAX_ERRORS=3
looks=${KC_CHECKS_LOOKS:-180}
start_looks=${KC_CHECKS_START_LOOKS:-15}
error_file=$(mktemp)
trap 'rm -f "$error_file"' EXIT

finished_looks=0
empty_looks=0
errors=0
for ((look = 1; look <= looks; look++)); do
  # gh exits non-zero while a check runs or has failed, and still prints them. Printing nothing is the only failure.
  checks=$(gh pr checks "$pull_request" ${repo_args[@]+"${repo_args[@]}"} --json bucket,name,startedAt,completedAt 2> "$error_file" || true)
  if jq -e 'length > 0' > /dev/null 2>&1 <<< "$checks"; then
    errors=0
    if jq -e 'all(.[]; .bucket != "pending")' > /dev/null <<< "$checks"; then
      finished_looks=$((finished_looks + 1))
    else
      finished_looks=0
    fi
    # Checks start at different moments, so two looks in a row have to find nothing running.
    [ "$finished_looks" -lt 2 ] || break
  elif [ "$checks" = "[]" ] || grep -q 'no checks reported' "$error_file"; then
    errors=0
    empty_looks=$((empty_looks + 1))
    if [ "$empty_looks" -ge "$start_looks" ]; then
      echo "$script_name: no check started on $pull_request" >&2
      exit 2
    fi
  else
    errors=$((errors + 1))
    if [ "$errors" -ge "$MAX_ERRORS" ]; then
      echo "$script_name: GitHub could not be read: $(cat "$error_file")" >&2
      exit 2
    fi
  fi
  [ "$look" -eq "$looks" ] || sleep "${KC_CHECKS_WAIT:-20}"
done
if ! jq -e 'length > 0' > /dev/null 2>&1 <<< "$checks"; then
  echo "$script_name: gave up waiting for the checks of $pull_request" >&2
  exit 2
fi

# A check that never ran has no times, or ones in the year 1, which some versions of jq read as real.
jq -r '.[]
  | (if any(.startedAt, .completedAt; . == null or . == "" or startswith("0001-")) then "-"
     else "\((.completedAt | fromdate) - (.startedAt | fromdate))s" end) as $time
  | [.bucket, $time, .name] | @tsv' <<< "$checks"
if [ "$finished_looks" -lt 2 ]; then
  echo "$script_name: gave up waiting; some checks may still run" >&2
  exit 2
fi
jq -e 'all(.[]; .bucket != "fail" and .bucket != "cancel")' > /dev/null <<< "$checks"

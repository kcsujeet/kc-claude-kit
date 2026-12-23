#!/usr/bin/env bash
# Says whether a change made something faster, or whether the difference is only noise.
#
# Usage: compare-timings.sh <before-file> <after-file>
#   Each file holds one time per line, all in the same unit. Blank lines and lines starting with # are skipped.
#
# Prints both medians with their range, the difference, and one verdict:
#   faster | slower   the medians are further apart than the times on either side spread (first to last quarter)
#   no clear change   the difference is within that noise: measure more, or drop the change
# Exits 0 with a verdict, and 2 on a usage error or on fewer than 5 times on a side: a few times prove nothing.
set -euo pipefail

readonly MIN_TIMES=5
script_name=$(basename "$0")
if [ "$#" -ne 2 ]; then
  echo "usage: $script_name <before-file> <after-file>" >&2
  exit 2
fi

# read_times <file>: its times, sorted. Fails on a line that is not a number, and on too few times.
read_times() {
  local file=$1 times count
  [ -r "$file" ] || { echo "$script_name: cannot read $file" >&2; return 2; }
  times=$(tr -d '\r' < "$file" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -vE '^(#|$)' || true)
  if [ -n "$times" ] && grep -qvE '^[0-9]+(\.[0-9]+)?$' <<< "$times"; then
    echo "$script_name: $file must hold one plain number per line" >&2
    return 2
  fi
  count=$(grep -c . <<< "$times" || true)
  if [ "$count" -lt "$MIN_TIMES" ]; then
    echo "$script_name: $file has $count times; measure at least $MIN_TIMES" >&2
    return 2
  fi
  sort -n <<< "$times"
}

before=$(read_times "$1") || exit 2
after=$(read_times "$2") || exit 2

awk '
  # The value a given part of the way through sorted times: 0.5 is the median.
  function value_at(times, count, part,    place, low) {
    place = 1 + (count - 1) * part
    low = int(place)
    if (low >= count) return times[count]
    return times[low] + (place - low) * (times[low + 1] - times[low])
  }
  function spread_of(times, count) { return value_at(times, count, 0.75) - value_at(times, count, 0.25) }
  function describe(name, times, count) {
    printf "%s: median %.2f, from %.2f to %.2f, %d times\n", name, value_at(times, count, 0.5), times[1], times[count], count
  }
  $0 == "--" { is_after = 1; next }
  is_after { after[++after_count] = $1 + 0; next }
  { before[++before_count] = $1 + 0 }
  END {
    describe("before", before, before_count)
    describe("after", after, after_count)
    old_median = value_at(before, before_count, 0.5)
    difference = old_median - value_at(after, after_count, 0.5)
    size = difference < 0 ? -difference : difference
    noise = spread_of(before, before_count)
    if (spread_of(after, after_count) > noise) noise = spread_of(after, after_count)
    percent = old_median > 0 ? 100 * difference / old_median : 0
    printf "difference: %.2f (%.0f%%), noise: %.2f\n", difference, percent, noise
    if (size <= noise) print "no clear change"
    else print (difference > 0 ? "faster" : "slower")
  }
' <<< "$before"$'\n--\n'"$after"

#!/usr/bin/env bash
# Tests skills/optimize/scripts/compare-timings.sh: a verdict only when the difference is bigger than the noise,
# and no verdict on too few times.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
compare=$(dirname "$tests_dir")/skills/optimize/scripts/compare-timings.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"
# write_times <name> <time>...: a file with one time per line; prints its path.
write_times() { local path=$work_dir/$1.txt; shift; printf '%s\n' "$@" > "$path"; echo "$path"; }
verdict() { bash "$compare" "$1" "$2" | tail -1; }
exit_code() { local status=0; bash "$compare" "$@" > /dev/null 2>&1 || status=$?; echo "$status"; }

slow=$(write_times slow 60 61 59 62 60)
fast=$(write_times fast 41 40 42 40 41)
expect_eq "a clear drop is faster" faster "$(verdict "$slow" "$fast")"
expect_eq "the same two the other way round is slower" slower "$(verdict "$fast" "$slow")"
expect_eq "the same times are no change" "no clear change" "$(verdict "$slow" "$slow")"

noisy_before=$(write_times noisy-before 50 70 55 66 60)
noisy_after=$(write_times noisy-after 47 68 54 63 57)
expect_eq "a small drop inside the noise is no change" "no clear change" "$(verdict "$noisy_before" "$noisy_after")"

spread_after=$(write_times spread-after 45 48 57 66 70)
expect_eq "steady times before do not hide noisy ones after" "no clear change" "$(verdict "$slow" "$spread_after")"
expect_eq "noisy times before do not hide behind steady ones after" "no clear change" "$(verdict "$spread_after" "$slow")"

one_bad_run=$(write_times one-bad-run 41 40 42 40 95)
expect_eq "one bad run does not hide a real drop" faster "$(verdict "$slow" "$one_bad_run")"

expect_contains "it prints the medians" "before: median 60.00, from 59.00 to 62.00, 5 times" "$(bash "$compare" "$slow" "$fast")"
expect_contains "it prints the difference in percent" "difference: 19.00 (32%)" "$(bash "$compare" "$slow" "$fast")"

six=$(write_times six 10 20 30 40 50 60)
expect_contains "the median of an even number of times lies between the middle two" "before: median 35.00" "$(bash "$compare" "$six" "$six")"

commented=$work_dir/commented.txt
printf '# old version, seconds\n\n 41 \r\n40\n42\n40\n41\n' > "$commented"
expect_eq "comments, blank lines and spaces are skipped" faster "$(verdict "$slow" "$commented")"

few=$(write_times few 60 61 59 62)
expect_eq "four times are too few" 2 "$(exit_code "$few" "$fast")"
expect_contains "too few times says how many it needs" "measure at least 5" "$(bash "$compare" "$few" "$fast" 2>&1 || true)"
words=$(write_times words 60 61 fast 62 60)
expect_eq "a line that is not a number is refused" 2 "$(exit_code "$slow" "$words")"
: > "$work_dir/empty.txt"
expect_eq "an empty file is refused" 2 "$(exit_code "$slow" "$work_dir/empty.txt")"
expect_eq "a missing file is refused" 2 "$(exit_code "$slow" "$work_dir/missing.txt")"
expect_eq "one file is a usage error" 2 "$(exit_code "$slow")"

exit "$failures"

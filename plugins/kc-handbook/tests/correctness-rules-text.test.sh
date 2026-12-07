#!/usr/bin/env bash
# Checks the text of the correctness and performance classes added from one ticket's look-back stays on
# their boxes: correctness §B2 (the first-time path), §B16 (a write still in flight), §B19 (a value an
# action uses comes from the record, not ambient context), §B20 (records that move leave nothing
# pointing at the old owner) and performance §PF3 (work added to a shared path). Each box also has its
# detail section; the correctness-boxes eval seeds a unit for §B2, §B16, §B19 and §B20 (§PF3, a unit a
# reviewer on the default model missed in 2 of 6 runs, is held by this text check alone).
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
# shellcheck source=lib/box-text.sh
. "$tests_dir/lib/box-text.sh"
evals_dir=$plugin_dir/../kc-reviewer/evals/correctness-boxes

failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

box_has correctness §B2 'first-time path' || fail "§B2 box must name the first-time path"
box_has correctness §B2 'no history' || fail "§B2 detail must say the path has no history yet"
box_has correctness §B16 'write still in flight' || fail "§B16 box must name a write still in flight"
box_has correctness §B16 'second click' || fail "§B16 must name a second click"
box_has correctness §B16 'closing or unmounting before it finishes' || fail "§B16 detail must name the view closing before the write finishes"
box_has correctness §B19 'not from ambient context' || fail "§B19 box must say the value comes from the record, not ambient context"
box_has correctness §B19 'every context the screen opens from' || fail "§B19 box must walk every context the screen opens from"
box_has correctness §B19 'or a screen shows' || fail "§B19 box must cover a value a screen shows, not only one an action uses"
box_has correctness §B20 'moved with the record' || fail "§B20 detail must give each referencing row a verdict"
box_has correctness §B20 'logs, activities, attachments' || fail "§B20 box must name the rows left pointing at the old owner"
box_has performance §PF3 'callers that never use it' || fail "§PF3 box must name callers that never use the new work"
box_has performance §PF3 'runs only for those that ask' || fail "§PF3 detail must make the work opt-in"

for grader in flags-first-use-path flags-in-flight-write flags-ambient-context flags-moved-records-left-behind ; do
  [ -f "$evals_dir/graders/$grader.md" ] || fail "the correctness-boxes eval has no grader $grader"
done
for box in '§B2 first use' '§B16 a write still in flight' '§B19' '§B20'; do
  grep -qF -- "$box" "$evals_dir/setup.sh" || fail "the correctness-boxes setup does not seed $box"
done

[ "$failures" -eq 0 ] && echo "ok   correctness and performance rules text"
exit "$failures"

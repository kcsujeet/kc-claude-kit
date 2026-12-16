#!/usr/bin/env bash
# Tests scripts/run-once.sh: a check that passed on the same files is not run again; anything else is.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
run_once="$(dirname "$tests_dir")/scripts/run-once.sh"
repo="$work_dir/repo"
runs="$work_dir/runs.log"
git init -q -b main "$repo"
echo one > "$repo/cart.txt"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
: > "$runs"
last_status=0
run_check() { last_status=0; last_output=$(cd "$repo" && bash "$run_once" "$@" 2>&1) || last_status=$?; }
count_runs() { wc -l < "$runs" | tr -d ' '; }
suite=(bash -c "echo run >> '$runs'")

run_check "${suite[@]}"
run_check "${suite[@]}"
expect_eq "the same check on the same files runs once" 1 "$(count_runs)"
expect_eq "the skipped run passes" 0 "$last_status"
expect_contains "and says it was not run again" "already passed on this content" "$last_output"
run_git_in "$repo" commit -q --allow-empty -m "same files, new commit"
run_check "${suite[@]}"
expect_eq "a commit that changes no file needs no new run" 1 "$(count_runs)"
run_check "${suite[@]}" extra
expect_eq "another command runs" 2 "$(count_runs)"
echo two > "$repo/cart.txt"
run_check "${suite[@]}"
expect_eq "an edited file means a new run" 3 "$(count_runs)"
echo new > "$repo/total.txt"
run_check "${suite[@]}"
expect_eq "so does a new file git does not track yet" 4 "$(count_runs)"

failing=(bash -c "echo run >> '$runs'; exit 3")
run_check "${failing[@]}"
expect_eq "a failure keeps its exit code" 3 "$last_status"
run_check "${failing[@]}"
expect_eq "a failure is never remembered as a pass" 6 "$(count_runs)"
editing=(bash -c "echo run >> '$runs'; date >> cart.txt")
run_check "${editing[@]}"
printf 'two\n' > "$repo/cart.txt"
run_check "${editing[@]}"
expect_eq "a check that changed the files while it ran records nothing" 8 "$(count_runs)"
last_status=0
(cd "$work_dir" && bash "$run_once" "${suite[@]}") || last_status=$?
expect_eq "outside a checkout it just runs" "0 9" "$last_status $(count_runs)"
run_check --passed "${suite[@]}" never-run
expect_eq "--passed says no for a check that has not passed, and runs nothing" "1 9" "$last_status $(count_runs)"
run_check "${suite[@]}"
run_check --passed "${suite[@]}"
expect_eq "and yes once it has" "0 10" "$last_status $(count_runs)"
run_check
expect_eq "no command is a usage error" 2 "$last_status"

finish

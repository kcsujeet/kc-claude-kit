#!/usr/bin/env bash
# Tests scripts/run-plugin-tests.sh: job listing, running a job's runners, and usage errors.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/run-plugin-tests.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passed=0 failed=0
expect_eq() {
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; echo "     expected: $2"; echo "     actual:   $3"; fi
}
expect_has() {
  if printf '%s\n' "$3" | grep -qF -- "$2"; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; echo "     missing: $2"; fi
}

reset_fake_repo() {
  rm -rf "$work_dir/repo"
  mkdir -p "$work_dir/repo/plugins"
}
# add_runner <plugin> <relative path under tests/> <exit code> <output line>
add_runner() {
  mkdir -p "$(dirname "$work_dir/repo/plugins/$1/tests/$2")"
  printf '#!/usr/bin/env bash\necho "%s"\nexit %s\n' "$4" "$3" > "$work_dir/repo/plugins/$1/tests/$2"
}
run_plugin_tests() {
  status=0
  output=$(cd "$work_dir/repo" && bash "$script" "$@" 2>&1) || status=$?
}

reset_fake_repo
add_runner kc-a one.sh 0 "one ran"
add_runner kc-a two.sh 0 "two ran"
run_plugin_tests kc-a
expect_eq "every runner passing exits 0" 0 "$status"
expect_has "the first runner's output is printed" "one ran" "$output"
expect_has "the second runner's output is printed" "two ran" "$output"
expect_has "each runner is headed by its outcome and path" "::group::ok " "$output"
expect_has "the count of runners is reported" "2 runner(s) passed" "$output"

reset_fake_repo
add_runner kc-a good.sh 0 "fine"
add_runner kc-a bad.sh 3 "broke"
run_plugin_tests kc-a
expect_eq "one failing runner fails the whole" 1 "$status"
expect_has "the failing runner is named" "plugins/kc-a/tests/bad.sh" "$(printf '%s\n' "$output" | grep '^FAIL ')"
expect_has "the failing runner's output is printed" "broke" "$output"
expect_has "the passing runner still ran" "fine" "$output"

reset_fake_repo
add_runner kc-a top.sh 0 "top ran"
add_runner kc-a fixtures/helper.sh 1 "helper ran"
run_plugin_tests kc-a
expect_eq "a script in a subdirectory of tests/ is not a runner" 0 "$status"
expect_eq "and is not run" "" "$(printf '%s\n' "$output" | grep 'helper ran' || true)"

reset_fake_repo
add_runner kc-handbook run-sweeps.sh 1 "sweeps ran"
add_runner kc-handbook other.sh 0 "other ran"
run_plugin_tests kc-handbook
expect_eq "the handbook's run-sweeps.sh is left out" 0 "$status"
expect_eq "and is not run" "" "$(printf '%s\n' "$output" | grep 'sweeps ran' || true)"

reset_fake_repo
add_runner kc-handbook run-sweeps.sh 0 "sweeps ran"
add_runner kc-a one.sh 0 "one ran"
run_plugin_tests --jobs
expect_eq "a plugin whose only runner is the handbook's run-sweeps.sh gets no job" '["kc-a"]' "$output"

reset_fake_repo
add_runner kc-a a-small.sh 0 "small ran"
add_runner kc-a z-large.sh 0 "large ran"
printf '# padding so this runner is the larger file\n%.0s' $(seq 1 50) >> "$work_dir/repo/plugins/kc-a/tests/z-large.sh"
run_plugin_tests kc-a
ran_order=$(grep ' ran$' <<< "$output" | paste -sd ' ' -)
expect_eq "the largest runner is listed first" "large ran small ran" "$ran_order"

reset_fake_repo
add_runner kc-b run-sweeps.sh 0 "b sweeps ran"
run_plugin_tests kc-b
expect_has "another plugin's run-sweeps.sh still runs" "b sweeps ran" "$output"

reset_fake_repo
mkdir -p "$work_dir/repo/plugins/kc-empty/tests"
run_plugin_tests kc-empty
expect_eq "a plugin with no runner is a usage error" 2 "$status"

# --- jobs of their own ---------------------------------------------------------
write_own_job_list() { mkdir -p "$work_dir/repo/scripts"; printf '# runners with a job of their own\n%s\n' "$@" > "$work_dir/repo/scripts/own-job-test-runners.txt"; }

reset_fake_repo
add_runner kc-a fast.sh 0 "fast ran"
add_runner kc-a slow.sh 0 "slow ran"
add_runner kc-b only.sh 0 "only ran"
add_runner kc-c lone.sh 0 "lone ran"
mkdir -p "$work_dir/repo/plugins/kc-none"
write_own_job_list "kc-a/slow.sh 90s" "kc-c/lone.sh 70s"
run_plugin_tests --jobs
expect_eq "--jobs lists each plugin's shared job, then each listed runner" '["kc-a","kc-b","kc-a/slow.sh","kc-c/lone.sh"]' "$output"
run_plugin_tests kc-a
expect_eq "a plugin's shared job leaves out its listed runner" "" "$(printf '%s\n' "$output" | grep 'slow ran' || true)"
expect_has "and runs the rest" "fast ran" "$output"
run_plugin_tests kc-a/slow.sh
expect_eq "a listed runner's job passes" 0 "$status"
expect_has "and runs only that runner" "1 runner(s) passed" "$output"

reset_fake_repo
add_runner kc-a bad.sh 1 "broke"
write_own_job_list "kc-a/bad.sh 90s"
run_plugin_tests kc-a/bad.sh
expect_eq "a listed runner that fails fails its job" 1 "$status"

reset_fake_repo
add_runner kc-a one.sh 0 "one ran"
write_own_job_list "kc-a/gone.sh 90s"
run_plugin_tests --jobs
expect_eq "--jobs fails on a listed runner that does not exist" 2 "$status"
run_plugin_tests kc-a/gone.sh
expect_eq "a job for a runner that does not exist is a usage error" 2 "$status"

reset_fake_repo
add_runner kc-a one.sh 0 "one ran"
run_plugin_tests --jobs
expect_eq "with no list, each plugin is one job" '["kc-a"]' "$output"

run_plugin_tests
expect_eq "a missing argument is a usage error" 2 "$status"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

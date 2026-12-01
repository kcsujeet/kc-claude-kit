#!/usr/bin/env bash
# Tests scripts/review-mode.sh: --mode over the KC_REVIEW_MODE environment variable over the settings
# files (a later file over an earlier one, so a project's over the user's), parallel when nothing
# sets it, and a value that is neither mode refused with where it came from.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
reader="$(dirname "$tests_dir")/scripts/review-mode.sh"
unset KC_REVIEW_MODE

user_file=$work_dir/user.json
project_file=$work_dir/project.json
printf '{"env":{"KC_REVIEW_MODE":"sequential"}}' > "$user_file"
printf '{"env":{"KC_OTHER":"1"}}' > "$project_file"

run_reader() { bash "$reader" "$@" 2>&1 || true; }

expect_eq "§G11 nothing set: parallel" parallel "$(run_reader "$work_dir/none.json")"
expect_eq "a setting in a settings file is read" sequential "$(run_reader "$user_file")"
expect_eq "a file that does not set it leaves the earlier one" sequential "$(run_reader "$user_file" "$project_file")"
printf '{"env":{"KC_REVIEW_MODE":"parallel"}}' > "$project_file"
expect_eq "a later file (the project's) wins over an earlier one (the user's)" parallel "$(run_reader "$user_file" "$project_file")"
expect_eq "the environment variable wins over the files" sequential "$(KC_REVIEW_MODE=sequential run_reader "$work_dir/none.json" "$project_file")"
expect_eq "--mode wins over the environment variable and the files" parallel "$(KC_REVIEW_MODE=sequential run_reader --mode parallel "$user_file")"
expect_eq "--mode sequential is accepted" sequential "$(run_reader --mode sequential "$project_file")"
expect_contains "a bad --mode is refused" 'is parallel or sequential, not "both"' "$(run_reader --mode both)"
expect_contains "a bad environment value names the variable" 'KC_REVIEW_MODE environment variable is parallel or sequential, not "fast"' "$(KC_REVIEW_MODE=fast run_reader "$user_file")"
printf '{"env":{"KC_REVIEW_MODE":"fast"}}' > "$project_file"
expect_contains "a bad file value names the file" "$project_file is parallel or sequential" "$(run_reader "$project_file")"
printf '{not json' > "$project_file"
expect_contains "a file that is not JSON is refused" "is not valid JSON" "$(run_reader "$project_file")"
status=0
bash "$reader" --mode > /dev/null 2>&1 || status=$?
expect_eq "--mode with no value exits 2" 2 "$status"
status=0
bash "$reader" --mode both > /dev/null 2>&1 || status=$?
expect_eq "a bad --mode exits 2" 2 "$status"

finish

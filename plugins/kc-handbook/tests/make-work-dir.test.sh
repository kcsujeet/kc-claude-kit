#!/usr/bin/env bash
# Tests kc_make_work_dir (scripts/lib/diff-lines.sh): the scratch folder a sweep makes when the
# system temp folder is denied, as in a sandboxed reviewer's shell.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
# shellcheck source=lib/denied-system-temp.sh
. "$tests_dir/lib/denied-system-temp.sh"
work_dir=$(mktemp -d)
trap 'chmod -R u+w "$work_dir"; rm -rf "$work_dir"' EXIT
denied_temp_bin=$(kc_make_denied_temp_bin "$work_dir")
passes=0
failures=0

check() {
  local label=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $label"; passes=$((passes + 1)); else echo "FAIL $label"; failures=$((failures + 1)); fi
}
# Prints the folder kc_make_work_dir makes for <diff-arg>, or its error, with the system temp folder
# denied. Usage: make_denied <diff-arg>
make_denied() {
  PATH="$denied_temp_bin:$PATH" bash -c '. "$1/scripts/lib/diff-lines.sh" && kc_make_work_dir "$2"' _ "$plugin_dir" "$1" 2>&1
}

mkdir -p "$work_dir/review"
: > "$work_dir/review/review.diff"
made_dir=$(make_denied "$work_dir/review/review.diff")
check "a denied system temp folder falls back to a folder beside the diff" test "$(dirname "$made_dir")" = "$work_dir/review"
check "the folder beside the diff exists" test -d "$made_dir"

stdin_status=0
stdin_output=$(make_denied -) || stdin_status=$?
check "stdin has no folder to fall back to, so it fails with the reason" grep -qF "cannot make a scratch folder" <<< "$stdin_output"
check "stdin fails with a non-zero exit" test "$stdin_status" -ne 0

mkdir -p "$work_dir/read-only"
: > "$work_dir/read-only/review.diff"
chmod a-w "$work_dir/read-only"
read_only_output=$(make_denied "$work_dir/read-only/review.diff" || true)
check "a read-only diff folder fails with the reason" grep -qF "cannot make a scratch folder" <<< "$read_only_output"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

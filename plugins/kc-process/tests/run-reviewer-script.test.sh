#!/usr/bin/env bash
# Tests scripts/run-reviewer-script.sh: it runs kc-reviewer's script by name with the caller's args
# and directory and passes its exit status on, in a checkout and in an install cache, and refuses a
# path, a missing script, no argument and a missing kc-reviewer.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passed=0 failed=0
expect_eq() {
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; echo "     expected: $2"; echo "     actual:   $3"; fi
}

# A process plugin copy beside a reviewer with one script that echoes its args and directory.
place() {
  local base=$1 process_dir=$2 reviewer_dir=$3
  mkdir -p "$base/$process_dir/scripts" "$base/$reviewer_dir/scripts"
  cp -R "$(dirname "$tests_dir")/scripts/run-reviewer-script.sh" "$(dirname "$tests_dir")/scripts/lib" "$base/$process_dir/scripts/"
  # shellcheck disable=SC2016 # the stub's own variables are written literally
  printf '#!/usr/bin/env bash\nprintf "args=%%s cwd=%%s\\n" "$*" "$PWD"\nexit "${STUB_EXIT:-0}"\n' > "$base/$reviewer_dir/scripts/echo-args.sh"
}

place "$work_dir/checkout" kc-process kc-reviewer
output=$(cd "$work_dir" && bash "$work_dir/checkout/kc-process/scripts/run-reviewer-script.sh" echo-args.sh one "two words")
expect_eq "a checkout: runs the reviewer's script with the args, from the caller's directory" "args=one two words cwd=$(cd "$work_dir" && pwd)" "$output"
status=0
STUB_EXIT=3 bash "$work_dir/checkout/kc-process/scripts/run-reviewer-script.sh" echo-args.sh > /dev/null || status=$?
expect_eq "its exit status is passed on" 3 "$status"

place "$work_dir/cache/mkt" kc-process/1.0.0 kc-reviewer/1.2.0
mkdir -p "$work_dir/cache/mkt/kc-reviewer/1.0.0/scripts"
printf '#!/usr/bin/env bash\necho old\n' > "$work_dir/cache/mkt/kc-reviewer/1.0.0/scripts/echo-args.sh"
output=$(bash "$work_dir/cache/mkt/kc-process/1.0.0/scripts/run-reviewer-script.sh" echo-args.sh x)
expect_eq "the cache: the highest installed version runs" "args=x cwd=$PWD" "$output"

status=0; bash "$work_dir/checkout/kc-process/scripts/run-reviewer-script.sh" > /dev/null 2>&1 || status=$?
expect_eq "no argument is a usage error" 2 "$status"
status=0; bash "$work_dir/checkout/kc-process/scripts/run-reviewer-script.sh" ../x.sh > /dev/null 2>&1 || status=$?
expect_eq "a path is refused" 2 "$status"
status=0; bash "$work_dir/checkout/kc-process/scripts/run-reviewer-script.sh" missing.sh > /dev/null 2>&1 || status=$?
expect_eq "a script kc-reviewer does not have is refused" 2 "$status"
rm -rf "$work_dir/checkout/kc-reviewer"
status=0; output=$(bash "$work_dir/checkout/kc-process/scripts/run-reviewer-script.sh" echo-args.sh 2>&1) || status=$?
expect_eq "no kc-reviewer beside it is refused" 2 "$status"
case "$output" in *"kc-reviewer is not installed"*) found=yes ;; *) found=no ;; esac
expect_eq "and says so" yes "$found"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

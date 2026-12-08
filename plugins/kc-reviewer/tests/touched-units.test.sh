#!/usr/bin/env bash
# Tests touched-units.sh, the kc-reviewer:skeptic's list of touched files (§SK3): it lists each changed non-test source file and each file an
# added line of one imports, so a new caller's existing helper (not in the diff) is listed.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
fixture="$tests_dir/fixtures/touched-units"
script="$plugin_dir/scripts/touched-units.sh"
passes=0
failures=0

check() {
  local label=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $label"; passes=$((passes + 1)); else echo "FAIL $label"; failures=$((failures + 1)); fi
}
lacks() { ! grep -qxF -- "$1" <<< "$2"; }

output=$(bash "$script" "$fixture/input.diff" "$fixture/repo")
check "§SK3 lists the changed source file" grep -qxF 'web/components/OrderList.tsx' <<< "$output"
check "§SK3 lists a relative import's existing file that is not in the diff" grep -qxF 'web/hooks/useOrders.ts' <<< "$output"
check "§SK3 lists an alias import resolved to its existing file" grep -qxF 'web/src/lib/format.ts' <<< "$output"
check "§SK3 lists an alias import that resolves to nothing as its spec" grep -qxF '@/lib/missing' <<< "$output"
check "§SK3 leaves out a package import" lacks react "$output"
check "§SK3 leaves out a test file and what it imports" lacks 'web/components/OrderList.test.tsx' "$output"
check "§SK3 prints each unit once, sorted" test "$output" = "$(sort -u <<< "$output")"
from_stdin=$(bash "$script" - "$fixture/repo" < "$fixture/input.diff")
check "§SK3 reads the diff from stdin" test "$from_stdin" = "$output"
check "§SK3 refuses a missing diff argument" bash -c "! bash '$script'"

# shellcheck source=../../kc-handbook/tests/lib/denied-system-temp.sh
. "$plugin_dir/../kc-handbook/tests/lib/denied-system-temp.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
cp "$fixture/input.diff" "$work_dir/input.diff"
denied_output=$(PATH="$(kc_make_denied_temp_bin "$work_dir"):$PATH" bash "$script" "$work_dir/input.diff" "$fixture/repo")
check "§SK3 runs when the system temp folder is denied" test "$denied_output" = "$output"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

#!/usr/bin/env bash
# Tests unit-surface-growth.sh, the kc-reviewer:skeptic's list of existing units that grew (§SK3): a member
# added to an existing props or options type, or a parameter added to an existing function; new files,
# other types and signatures that gained no parameter are left out.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
fixture="$tests_dir/fixtures/unit-surface-growth"
script="$(dirname "$tests_dir")/scripts/unit-surface-growth.sh"

output=$(bash "$script" "$fixture/input.diff" "$fixture/repo")
expect_eq "§SK3 lists exactly the grown units, the added line in the new file" "$(cat "$fixture/expected.txt")" "$output"
expect_contains "§SK3 flags a member added to an existing props type" "web/Button.tsx:4:" "$output"
expect_contains "§SK3 flags a parameter added to an existing function" "api/orders.rb:2:   def total(order, currency)" "$output"
expect_not_contains "§SK3 passes a member of a type that is not props or options" "width" "$output"
expect_not_contains "§SK3 passes a new file" "CardProps" "$output"
expect_not_contains "§SK3 passes a signature changed without a new parameter" "def tax" "$output"
expect_eq "§SK3 reads the diff from stdin" "$output" "$(bash "$script" - "$fixture/repo" < "$fixture/input.diff")"
expect_eq "§SK3 refuses a missing diff argument" refused "$(bash "$script" >/dev/null 2>&1 && echo ran || echo refused)"

finish

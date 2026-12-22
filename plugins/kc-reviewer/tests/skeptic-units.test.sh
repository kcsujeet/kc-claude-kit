#!/usr/bin/env bash
# Tests skeptic-units.sh (kc-reviewer:skeptic, §SK1): `list` names every unit the diff adds (a file,
# function, hook, component, constant, test, config key), every existing unit that grew and every existing
# file it touches, a one-expression helper in its own file included; `check` fails a SKEPTIC: block that
# leaves a listed unit without `keep: <reason>` or a finding.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
fixture="$tests_dir/fixtures/skeptic-units"
script="$(dirname "$tests_dir")/scripts/skeptic-units.sh"

units=$(bash "$script" list "$fixture/input.diff" "$fixture/repo")
expect_contains "§SK1 lists the one-expression helper's own new file" "new file web/src/utils/messages.ts" "$units"
expect_contains "§SK1 lists the one-expression helper itself" "new function web/src/utils/messages.ts:1 isAiReplyPending" "$units"
expect_contains "§SK1 lists a new constant in an existing component file" "new constant web/src/components/MessageRow.tsx:8 MAX_PREVIEW" "$units"
expect_contains "§SK1 lists a new test" "new test web/src/components/MessageRow.test.tsx:1 shows the pending badge" "$units"
expect_contains "§SK1 lists a config key added to an existing config file" "new config config/settings.json:3 aiReplyPoll" "$units"
expect_contains "§SK7 lists a prop added to an existing props type" "grew web/src/components/MessageRow.tsx:5" "$units"
expect_contains "§SK7 lists the existing file the change touches" "touched web/src/components/MessageRow.tsx" "$units"
expect_not_contains "§SK7 a new file is not listed as touched" "touched web/src/utils/messages.ts" "$units"
expect_eq "§SK1 reads the diff from stdin" "$units" "$(bash "$script" list - "$fixture/repo" < "$fixture/input.diff")"

finish

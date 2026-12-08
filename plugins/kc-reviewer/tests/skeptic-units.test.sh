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
agent="$(dirname "$tests_dir")/agents/skeptic.md"

units=$(bash "$script" list "$fixture/input.diff" "$fixture/repo")
expect_contains "§SK1 lists the one-expression helper's own new file" "new file web/src/utils/messages.ts" "$units"
expect_contains "§SK1 lists the one-expression helper itself" "new function web/src/utils/messages.ts:1 isAiReplyPending" "$units"
expect_contains "§SK1 lists a new constant in an existing component file" "new constant web/src/components/MessageRow.tsx:8 MAX_PREVIEW" "$units"
expect_contains "§SK1 lists a new test" "new test web/src/components/MessageRow.test.tsx:1 shows the pending badge" "$units"
expect_contains "§SK1 lists a config key added to an existing config file" "new config config/settings.json:3 aiReplyPoll" "$units"
expect_contains "§SK3 lists a prop added to an existing props type" "grew web/src/components/MessageRow.tsx:5" "$units"
expect_contains "§SK3 lists the existing file the change touches" "touched web/src/components/MessageRow.tsx" "$units"
expect_not_contains "§SK3 a new file is not listed as touched" "touched web/src/utils/messages.ts" "$units"
expect_eq "§SK1 reads the diff from stdin" "$units" "$(bash "$script" list - "$fixture/repo" < "$fixture/input.diff")"

# A block answering every unit passes; one that leaves the helper out, or keeps it with a one-word reason, fails.
block="$work_dir/skeptic.txt"
{
  printf 'SKEPTIC:\nUNITS:\n'
  while IFS= read -r unit; do printf -- '- %s: keep: needed by the row badge it renders\n' "$unit"; done <<< "$units"
  printf 'FINDINGS:\n- none\n'
} > "$block"
expect_eq "§SK1 a block with keep: or a finding per unit passes" passed "$(bash "$script" check "$block" "$fixture/input.diff" "$fixture/repo" >/dev/null 2>&1 && echo passed || echo failed)"
grep -v 'isAiReplyPending' "$block" > "$work_dir/missing.txt"
output=$(bash "$script" check "$work_dir/missing.txt" "$fixture/input.diff" "$fixture/repo" 2>&1) && status=passed || status=failed
expect_eq "§SK1 a block missing the one-expression helper fails" failed "$status"
expect_contains "§SK1 it names the missing unit" "new function web/src/utils/messages.ts:1 isAiReplyPending" "$output"
sed 's/^- \(new function [^:]*:1 isAiReplyPending\): keep: .*/- \1: finding: one expression in its own file; inline it at both callers/' "$block" > "$work_dir/finding.txt"
expect_eq "§SK1 a finding answers the unit" passed "$(bash "$script" check "$work_dir/finding.txt" "$fixture/input.diff" "$fixture/repo" >/dev/null 2>&1 && echo passed || echo failed)"
sed 's/^- \(new function [^:]*:1 isAiReplyPending\): keep: .*/- \1: keep: fine/' "$block" > "$work_dir/one-word.txt"
expect_eq "§SK1 a keep: reason under three words does not answer the unit" failed "$(bash "$script" check "$work_dir/one-word.txt" "$fixture/input.diff" "$fixture/repo" >/dev/null 2>&1 && echo passed || echo failed)"
expect_eq "a missing block file is a usage error" 2 "$(bash "$script" check "$work_dir/none.txt" "$fixture/input.diff" "$fixture/repo" >/dev/null 2>&1; echo $?)"
expect_eq "an unknown mode is a usage error" 2 "$(bash "$script" count "$fixture/input.diff" >/dev/null 2>&1; echo $?)"

# The agent and the skill hold the box ids the script serves, and the reuse and wrapper rules moved from simplicity.
expect_contains "§SK2 the agent searches before a new unit is kept (existing-matches.sh)" "existing-matches.sh" "$(cat "$agent")"
expect_contains "§SK2 the agent runs same-field-types.sh and wrapped-imports.sh" "wrapped-imports.sh" "$(grep same-field-types.sh "$agent")"
expect_contains "§SK2 a wrapper around one plain expression fails at any caller count" "any caller count" "$(cat "$agent")"
expect_contains "§SK5 the agent never reads the author's notes" "author's notes" "$(cat "$agent")"

finish

#!/usr/bin/env bash
# Tests kc-engineer:reproduce-the-issue: the skill holds the reproduce-first rules (§RP1 to §RP3), kc-engineer:assess no
# longer does.
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
reproduce_skill=$plugin_dir/skills/reproduce-the-issue/SKILL.md
assess_skill=$plugin_dir/skills/assess/SKILL.md
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }
check_has() { # check_has <label> <file> <pattern>
  if [ -r "$2" ] && grep -Eiq -- "$3" "$2"; then ok "$1"; else fail "$1"; fi
}
check_lacks() {
  if [ -r "$2" ] && ! grep -Eiq -- "$3" "$2"; then ok "$1"; else fail "$1"; fi
}

check_has "the skill is named reproduce-the-issue" "$reproduce_skill" '^name: reproduce-the-issue$'
check_has "§RP1 asks for a Reproduced: line per problem, or Not reproduced: with why" "$reproduce_skill" '^- \[ \] §RP1 .*Reproduced:.*Not reproduced:'
check_has "§RP1 says a copy of one layer is no reproduction" "$reproduce_skill" '^- \[ \] §RP1 .*copy of one layer'
check_has "§RP2 reads what the failing run records before any code" "$reproduce_skill" '^- \[ \] §RP2 .*before.*code'
check_has "§RP3 says an app on a local port served from a checkout with no changes is not held by the QA guard" "$reproduce_skill" '^- \[ \] §RP3 .*local port.*no changes.*not hold'
check_has "the skill names the reporter's entry point, runtime and version, environment and real-shaped data" "$reproduce_skill" 'entry point.*runtime and version.*environment.*real-shaped data'
check_lacks "assess no longer holds the Reproduced: box (it moved to §RP1)" "$assess_skill" '§AS[1] '
check_lacks "assess no longer has the reproduce steps" "$assess_skill" 'Reproduce the failure first'
check_has "assess keeps its other steps (claims, readers, approval)" "$assess_skill" 'List every reader of the broken value'
check_lacks "assess does not name its sibling" "$assess_skill" 'reproduce-the-issue'
check_lacks "the skill does not name assess" "$reproduce_skill" 'kc-engineer:assess|assess'

echo "$failures failed"
[ "$failures" -eq 0 ]

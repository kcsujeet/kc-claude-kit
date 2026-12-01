#!/usr/bin/env bash
# Tests scripts/check-skill-composition.sh: a topic skill that names a role skill fails; a role
# skill that loads topic skills, and a workflow skill that names a role, pass.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/check-skill-composition.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passed=0 failed=0
expect_eq() {
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; echo "     expected: $2"; echo "     actual:   $3"; fi
}

repo=$work_dir/repo
skills=$repo/plugins/kc-conventions/skills
mkdir -p "$repo/plugins/kc-gates/agents" "$skills/kc-react" "$skills/kc-naming" "$skills/kc-staff-frontend-engineer" "$skills/kc-do-a-task"
printf 'Invoke kc-conventions:kc-react first.\n' > "$repo/plugins/kc-gates/agents/react-gate.md"
printf 'Invoke kc-conventions:kc-naming first.\n' > "$repo/plugins/kc-gates/agents/naming-gate.md"
printf '# React\nKeys are stable.\n' > "$skills/kc-react/SKILL.md"
printf '# Naming\nNames state the role.\n' > "$skills/kc-naming/SKILL.md"
printf '# Staff frontend engineer\nLoads kc-conventions:kc-react and kc-naming.\n' > "$skills/kc-staff-frontend-engineer/SKILL.md"
printf '# Do a task\nFrontend work: kc-staff-frontend-engineer.\n' > "$skills/kc-do-a-task/SKILL.md"

status=0; output=$(bash "$script" "$repo" 2>&1) || status=$?
expect_eq "a role that loads topics, and a workflow that names the role, pass" 0 "$status"

printf '# React\nProp drilling: see kc-staff-frontend-engineer.\n' > "$skills/kc-react/SKILL.md"
status=0; output=$(bash "$script" "$repo" 2>&1) || status=$?
expect_eq "a topic skill that points up to a role fails" 1 "$status"
case "$output" in *"plugins/kc-conventions/skills/kc-react/SKILL.md:2: topic skill kc-react names role skill kc-staff-frontend-engineer"*) found=yes ;; *) found=no ;; esac
expect_eq "it names the file, line, topic and role" yes "$found"

mkdir -p "$skills/kc-naming/references"
printf 'Compare kc-staff-backend-engineer.\n' > "$skills/kc-naming/references/detail.md"
output=$(bash "$script" "$repo" 2>&1) || true
expect_eq "a topic's reference file is checked too, each hit reported" 2 "$(printf '%s\n' "$output" | grep -c 'names role skill')"

status=0; bash "$script" "$work_dir/none" > /dev/null 2>&1 || status=$?
expect_eq "a folder with no plugins is a usage error" 2 "$status"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

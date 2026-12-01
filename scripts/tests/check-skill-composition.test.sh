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

printf 'Compare nothing.\n' > "$skills/kc-naming/references/detail.md"
printf '# React\nKeys are stable.\n' > "$skills/kc-react/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "back to a clean tree: passes" 0 "$status"

# A cycle: the workflow names its step, and the step names the workflow back.
printf '# Assess\nStep 1 of kc-do-a-task.\n' > "$skills/kc-naming/SKILL.md"
printf '# Do a task\nFirst kc-naming, then kc-staff-frontend-engineer.\n' > "$skills/kc-do-a-task/SKILL.md"
status=0; output=$(bash "$script" "$repo" 2>&1) || status=$?
expect_eq "a step that names the workflow running it fails as a cycle" 1 "$status"
case "$output" in *"kc-conventions/kc-naming names kc-conventions/kc-do-a-task at plugins/kc-conventions/skills/kc-naming/SKILL.md:2"*) found=yes ;; *) found=no ;; esac
expect_eq "it names each link of the cycle with its file and line" yes "$found"

# A longer cycle through three siblings.
mkdir -p "$skills/kc-a" "$skills/kc-b" "$skills/kc-c"
printf '# Naming\n' > "$skills/kc-naming/SKILL.md"
printf 'see kc-b\n' > "$skills/kc-a/SKILL.md"; printf 'see kc-c\n' > "$skills/kc-b/SKILL.md"; printf 'see kc-a\n' > "$skills/kc-c/SKILL.md"
status=0; output=$(bash "$script" "$repo" 2>&1) || status=$?
expect_eq "a cycle through three skills fails" 1 "$status"
case "$output" in *"kc-conventions/kc-a -> kc-conventions/kc-b -> kc-conventions/kc-c -> kc-conventions/kc-a"*|*"kc-conventions/kc-b -> kc-conventions/kc-c -> kc-conventions/kc-a -> kc-conventions/kc-b"*|*"kc-conventions/kc-c -> kc-conventions/kc-a -> kc-conventions/kc-b -> kc-conventions/kc-c"*) found=yes ;; *) found=no ;; esac
expect_eq "it prints the cycle's path" yes "$found"
printf 'end\n' > "$skills/kc-c/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a chain with no way back passes" 0 "$status"

# Two plugins may hold a skill of the same name: each is its own node, so no false cycle.
mkdir -p "$repo/plugins/other/skills/kc-a"
printf 'end\n' > "$skills/kc-a/SKILL.md"
printf 'see kc-c\n' > "$repo/plugins/other/skills/kc-a/SKILL.md"
printf 'see kc-a\n' > "$skills/kc-c/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a same-named skill in another plugin is not the same skill: no cycle" 0 "$status"
printf 'see other:kc-a\n' > "$skills/kc-c/SKILL.md"
printf 'see kc-conventions:kc-c\n' > "$repo/plugins/other/skills/kc-a/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a cycle written with plugin prefixes across plugins fails" 1 "$status"
rm -rf "$repo/plugins/other"

# A bare name means the skill in the same plugin, even when an earlier plugin has one of that name.
mkdir -p "$repo/plugins/aaa/skills/kc-c" "$skills/kc-e"
printf 'see kc-conventions:kc-e\n' > "$repo/plugins/aaa/skills/kc-c/SKILL.md"
printf 'see kc-c\n' > "$skills/kc-e/SKILL.md"
printf 'end\n' > "$skills/kc-c/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a bare name resolves to the same plugin's skill: no false cycle" 0 "$status"
rm -rf "$repo/plugins/aaa" "$skills/kc-e"

# A skill naming itself is no cycle.
printf 'kc-c again\n' > "$skills/kc-c/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a skill naming itself passes" 0 "$status"

status=0; bash "$script" "$work_dir/none" > /dev/null 2>&1 || status=$?
expect_eq "a folder with no plugins is a usage error" 2 "$status"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

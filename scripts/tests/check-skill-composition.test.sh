#!/usr/bin/env bash
# Tests scripts/check-skill-composition.sh: a plugin naming another plugin's skill or agent at or above
# its own layer fails (process -> roles -> handbook only); skills that name each other in a cycle fail;
# a role that loads topic skills, and a workflow that names a role, pass.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/check-skill-composition.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passed=0 failed=0
expect_eq() {
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; echo "     expected: $2"; echo "     actual:   $3"; fi
}

repo=$work_dir/repo
skills=$repo/plugins/kc-handbook/skills
mkdir -p "$skills/react" "$skills/naming" "$skills/staff-frontend-engineer" "$skills/do-a-task"
printf '# React\nKeys are stable.\n' > "$skills/react/SKILL.md"
printf '# Naming\nNames state the role.\n' > "$skills/naming/SKILL.md"
printf '# Staff frontend engineer\nLoads kc-handbook:react and kc-handbook:naming.\n' > "$skills/staff-frontend-engineer/SKILL.md"
printf '# Do a task\nFrontend work: kc-handbook:staff-frontend-engineer.\n' > "$skills/do-a-task/SKILL.md"

status=0; output=$(bash "$script" "$repo" 2>&1) || status=$?
expect_eq "a role that loads topics, and a workflow that names the role, pass" 0 "$status"

# A cycle: the workflow names its step, and the step names the workflow back.
printf '# Naming\nStep 1 of kc-handbook:do-a-task.\n' > "$skills/naming/SKILL.md"
status=0; output=$(bash "$script" "$repo" 2>&1) || status=$?
expect_eq "a step that names the workflow running it fails as a cycle" 1 "$status"
case "$output" in *"kc-handbook/naming names kc-handbook/do-a-task at plugins/kc-handbook/skills/naming/SKILL.md:2"*) found=yes ;; *) found=no ;; esac
expect_eq "it names each link of the cycle with its file and line" yes "$found"

# A longer cycle through three siblings.
mkdir -p "$skills/a" "$skills/b" "$skills/c"
printf '# Naming\n' > "$skills/naming/SKILL.md"
printf 'see kc-handbook:b\n' > "$skills/a/SKILL.md"; printf 'see kc-handbook:c\n' > "$skills/b/SKILL.md"; printf 'see kc-handbook:a\n' > "$skills/c/SKILL.md"
status=0; output=$(bash "$script" "$repo" 2>&1) || status=$?
expect_eq "a cycle through three skills fails" 1 "$status"
case "$output" in *"kc-handbook/a -> kc-handbook/b -> kc-handbook/c -> kc-handbook/a"*|*"kc-handbook/b -> kc-handbook/c -> kc-handbook/a -> kc-handbook/b"*|*"kc-handbook/c -> kc-handbook/a -> kc-handbook/b -> kc-handbook/c"*) found=yes ;; *) found=no ;; esac
expect_eq "it prints the cycle's path" yes "$found"
printf 'end\n' > "$skills/c/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a chain with no way back passes" 0 "$status"

# Two plugins may hold a skill of the same name: each is its own node, so no false cycle.
mkdir -p "$repo/plugins/other/skills/a"
printf 'end\n' > "$skills/a/SKILL.md"
printf 'see kc-handbook:c\n' > "$repo/plugins/other/skills/a/SKILL.md"
printf 'see kc-handbook:a\n' > "$skills/c/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a same-named skill in another plugin is not the same skill: no cycle" 0 "$status"
printf 'see other:a\n' > "$skills/c/SKILL.md"
printf 'see kc-handbook:c\n' > "$repo/plugins/other/skills/a/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a cycle across plugins fails" 1 "$status"
rm -rf "$repo/plugins/other"

# A bare word is no link: only <plugin>:<skill> names a skill.
printf 'see a\n' > "$skills/c/SKILL.md"; printf 'see c\n' > "$skills/a/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a bare skill name is not a link: no cycle" 0 "$status"

# A skill naming itself is no cycle.
printf 'kc-handbook:c again\n' > "$skills/c/SKILL.md"
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "a skill naming itself passes" 0 "$status"

# Plugins link one way: process -> roles -> handbook.
layer_repo=$work_dir/layers
make_skill() { mkdir -p "$layer_repo/plugins/$1/skills/$2"; printf '%s\n' "$3" > "$layer_repo/plugins/$1/skills/$2/SKILL.md"; }
make_agent() { mkdir -p "$layer_repo/plugins/$1/agents"; printf '%s\n' "$2" > "$layer_repo/plugins/$1/agents/$3.md"; }
reset_layers() {
  rm -rf "$layer_repo"
  make_skill kc-handbook naming "# Naming"
  make_skill kc-engineer assess "Loads kc-handbook:naming."
  make_skill kc-reviewer code-review "Grades with kc-handbook:naming."
  make_agent kc-reviewer "Loads kc-handbook:naming." reviewer
  make_skill kc-qa qa "# QA"
  make_skill kc-process do-a-task "Runs kc-engineer:assess, kc-reviewer:code-review, kc-reviewer:reviewer and kc-qa:test-the-change."
}
run_layers() { status=0; output=$(bash "$script" "$layer_repo" 2>&1) || status=$?; }

reset_layers; run_layers
expect_eq "process -> roles -> handbook passes" 0 "$status"

reset_layers; make_skill kc-engineer assess "Loads kc-handbook:naming, then kc-qa:test-the-change."; run_layers
expect_eq "a role naming another role fails" 1 "$status"
case "$output" in *"plugins/kc-engineer/skills/assess/SKILL.md:1: kc-engineer names kc-qa:test-the-change; links point one way"*) found=yes ;; *) found=no ;; esac
expect_eq "it names the file, line, plugin and token" yes "$found"

reset_layers; make_agent kc-reviewer "Walk it with kc-qa:test-the-change." reviewer; run_layers
expect_eq "a role's agent naming another role's skill fails" 1 "$status"

reset_layers; make_skill kc-handbook naming "Used by kc-engineer:assess."; run_layers
expect_eq "the handbook naming a role fails" 1 "$status"

reset_layers; make_skill kc-engineer assess "Hand-off is kc-process:do-a-task."; run_layers
expect_eq "a role naming the process fails" 1 "$status"

reset_layers; make_skill kc-engineer assess "See kc-engineer:assess again and https://example.test/a:b and note:this."; run_layers
expect_eq "a plugin naming itself, a URL and a word with a colon pass" 0 "$status"

reset_layers; make_skill kc-autopilot run "Runs kc-process:do-a-task and kc-reviewer:reviewer."; run_layers
expect_eq "a plugin outside the layers may name any layer" 0 "$status"

reset_layers; make_skill kc-autopilot run "# Run"; make_skill kc-process do-a-task "Hands to kc-autopilot:run."; run_layers
expect_eq "a layered plugin naming one outside the layers fails" 1 "$status"

# A skill whose front matter name differs from its folder fails, naming the file and line.
name_repo=$work_dir/names
mkdir -p "$name_repo/plugins/kc-qa/skills/check-orders" "$name_repo/plugins/kc-handbook/skills/naming"
printf '# Naming\n' > "$name_repo/plugins/kc-handbook/skills/naming/SKILL.md"
printf -- '---\nname: check-orders\ndescription: "Checks an order."\n---\nLoads kc-handbook:naming.\n' > "$name_repo/plugins/kc-qa/skills/check-orders/SKILL.md"
status=0; output=$(bash "$script" "$name_repo" 2>&1) || status=$?
expect_eq "a skill named after its folder passes" 0 "$status"
printf -- '---\nname: orders\ndescription: "Checks an order."\n---\nLoads kc-handbook:naming.\n' > "$name_repo/plugins/kc-qa/skills/check-orders/SKILL.md"
status=0; output=$(bash "$script" "$name_repo" 2>&1) || status=$?
expect_eq "a skill whose name differs from its folder fails" 1 "$status"
case "$output" in *"plugins/kc-qa/skills/check-orders/SKILL.md:2: the skill is named orders but sits in folder check-orders"*) found=yes ;; *) found=no ;; esac
expect_eq "the misnamed skill is reported with its file and line" yes "$found"

status=0; bash "$script" "$work_dir/none" > /dev/null 2>&1 || status=$?
expect_eq "a folder with no plugins is a usage error" 2 "$status"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

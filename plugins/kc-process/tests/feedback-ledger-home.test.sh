#!/usr/bin/env bash
# Tests feedback-ledger.sh check's placement fields (kc-process:look-back §LB9, and §LB4 widening a rule only
# inside its home's purpose): with --repo, a lesson's purpose: must be quoted from its home: skill's
# description, and a home that names nothing in the checkout fails.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/feedback-ledger.sh"
require_jq

repo=$work_dir/repo
mkdir -p "$repo/tests" "$repo/plugins/kit/skills/kc-shape"
git init -q "$repo"
run_git() { git -C "$repo" -c user.email=t@example.com -c user.name=t "$@"; }
printf 'echo 1\n' > "$repo/tool.sh"
run_git add -A && run_git commit -q -m base && run_git branch base
printf 'echo 2\n' > "$repo/tool.sh"
# shellcheck disable=SC2016 # the fixture test is written literally
printf '[ "$(bash "$(dirname "$0")/../tool.sh")" = 2 ]\n' > "$repo/tests/good.test.sh"
printf -- '---\nname: kc-shape\ndescription: Use before code that stores something new: write the shape,\n  compare two.\n---\n' > "$repo/plugins/kit/skills/kc-shape/SKILL.md"
run_git add -A && run_git commit -q -m lesson
diff_file=$work_dir/lesson.diff
printf -- '--- a/rules.md\n+++ b/rules.md\n+- [ ] §B13 A new kind of actor\n--- a/tool.sh\n+++ b/tool.sh\n+echo 2\n--- /dev/null\n+++ b/tests/good.test.sh\n+x\n' > "$diff_file"
printf 'F1\ttyped\tput it somewhere\n' > "$work_dir/list.tsv"
mkdir -p "$work_dir/rules"
record_fields=$'class:a name that hides what a value is\texamples:an order total; a storefront slug; a webhook payload\tmust-not-fire:a total that is a whole number of units\tmechanism:check\tproof:tests/good.test.sh\tladder:a total read as cents -> a rename check -> a name that hides what a value is'

check_home() {
  printf 'approved\tgo ahead\nF1\tlesson\t§B13\theld-by:tests/good.test.sh\t%s\t%s\n' "$record_fields" "$1" > "$work_dir/ledger.tsv"
  home_output=$(bash "$script" check "$work_dir/list.tsv" "$work_dir/ledger.tsv" --diff "$diff_file" --rules "$work_dir/rules" --repo "$repo" --base base 2>&1) && home_actual=passed || home_actual=failed
}

check_home $'home:kc-shape\tpurpose:Write the shape, compare TWO'
expect_eq "§LB9: a purpose quoted from the home skill's description passes, case and spacing ignored" passed "$home_actual"
check_home $'home:kc-shape\tpurpose:where interface state lives'
expect_eq "§LB9, §LB4: a purpose the home skill's description does not hold fails (a rule widens only inside its home's purpose)" failed "$home_actual"
expect_contains "it says to place the lesson where it fits or propose a new skill" "F1: lesson purpose: \"where interface state lives\" is not in the description of kc-shape" "$home_output"
check_home $'home:kc-staff-designer\tpurpose:think like a staff designer'
expect_eq "§LB9: a home that names no skill or file in the checkout fails" failed "$home_actual"
expect_contains "it asks for the skill the lesson fits, or the new one" "F1: lesson home:kc-staff-designer names no skill or file in $repo" "$home_output"
check_home $'home:tool.sh\tpurpose:anything at all'
expect_eq "§LB9: a home file with no description needs only a non-empty purpose" passed "$home_actual"

finish

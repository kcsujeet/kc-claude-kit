#!/usr/bin/env bash
# Tests that each review sweep added for a box is named by that box and flags its fixture case:
# §KZ6 unit-surface-growth.sh and §FE3 drilled-props.sh. The exact output of each sweep is held by
# kc-handbook's run-sweeps.sh (run-sweeps.sh plugins/kc-engineer); this holds the box-to-sweep link and the case each catches.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=../../kc-handbook/tests/lib/sweep-fixtures.sh
. "$tests_dir/../../kc-handbook/tests/lib/sweep-fixtures.sh"
fixtures_dir="$work_dir/fixtures"
kc_write_sweep_fixtures "$tests_dir" "$fixtures_dir"
passes=0
failures=0

check() {
  local label=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $label"; passes=$((passes + 1)); else echo "FAIL $label"; failures=$((failures + 1)); fi
}

# Runs a sweep on its fixture, with the fixture's repo as a git work tree when it has one.
run_sweep() {
  local topic=$1 sweep=$2 fixture="$fixtures_dir/$1/$2" repo_copy
  if [ -d "$fixture/repo" ]; then
    repo_copy="$work_dir/$sweep"
    cp -R "$fixture/repo" "$repo_copy"
    git -C "$repo_copy" init -q
    (cd "$repo_copy" && find . -type f -not -path './.git/*' | sed 's|^\./||') | while IFS= read -r path; do
      if [ -f "$fixture/untracked.txt" ] && grep -qxF "$path" "$fixture/untracked.txt"; then continue; fi
      git -C "$repo_copy" add -- "$path"
    done
    bash "$plugin_dir/skills/$topic/scripts/$sweep.sh" "$fixture/input.diff" "$repo_copy"
  else
    bash "$plugin_dir/skills/$topic/scripts/$sweep.sh" "$fixture/input.diff"
  fi
}

lacks() { ! grep -q -- "$1" <<< "$2"; }
box_names_sweep() { grep -E "^- \[ \] $1 .*$2" "$plugin_dir/skills/$3/SKILL.md"; }

check "§KZ6 box names unit surface growth" box_names_sweep '§KZ6' 'unit surface growth' kaizen
output=$(run_sweep kaizen unit-surface-growth)
check "§KZ6 flags a member added to an existing props type" grep -q 'Button.tsx:4: .*tone' <<< "$output"
check "§KZ6 flags a parameter added to an existing function" grep -q 'orders.rb:2: .*def total(order, currency)' <<< "$output"
check "§KZ6 passes a member of a type that is not props or options, an object literal after a props type, and a new file" lacks 'width\|size\|CardProps\|title' "$output"
check "§KZ6 passes a function whose signature changed without a new parameter" lacks 'def tax' "$output"

check "§FE3 box names drilled props" box_names_sweep '§FE3' 'drilled props' staff-frontend-engineer
output=$(run_sweep staff-frontend-engineer drilled-props)
check "§FE3 flags a prop handed on unchanged in two component files" grep -q 'OrderFooter.tsx:21: .*hasUnsavedNotes={hasUnsavedNotes}' <<< "$output"
check "§FE3 passes a renamed value (even in two files), a name passed in one file only, and tests" lacks 'onClose\|onSave\|currency\|OrderPage.test' "$output"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

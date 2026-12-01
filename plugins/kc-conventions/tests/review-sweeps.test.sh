#!/usr/bin/env bash
# Tests that each review sweep added for a box is named by that box and flags its fixture case:
# §R12 pass-through-hooks.sh, §P1 near-copies.sh, §N14 near-synonym-names.sh. The exact output of
# each sweep is held by run-sweeps.sh; this holds the box-to-sweep link and the case each catches.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passes=0
failures=0

check() {
  local label=$1; shift
  if "$@" >/dev/null 2>&1; then echo "ok   $label"; passes=$((passes + 1)); else echo "FAIL $label"; failures=$((failures + 1)); fi
}

# Runs a sweep on its fixture, with the fixture's repo as a git work tree when it has one.
run_sweep() {
  local topic=$1 sweep=$2 fixture="$tests_dir/sweeps/$1/$2" repo_copy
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

check "§R12 box names pass-through-hooks.sh" box_names_sweep '§R12' 'pass-through-hooks\.sh' kc-react
check "§P1 box names near-copies.sh" box_names_sweep '§P1' 'near-copies\.sh' kc-simplicity
check "§N14 box names near-synonym-names.sh" box_names_sweep '§N14' 'near-synonym-names\.sh' kc-naming

check "§C12 box names thin-wrappers.sh" box_names_sweep '§C12' 'thin-wrappers\.sh' kc-clarity
check "§C12 box fails a wrapper at any caller count" box_names_sweep '§C12' 'any caller count' kc-clarity
check "§P11 box no longer lets a caller count rescue a wrapper" box_names_sweep '§P11' 'any caller count' kc-simplicity
check "§N2 box covers a constant comparison in a ternary test or call argument" box_names_sweep '§N2' 'ternary test or call argument' kc-naming

output=$(run_sweep kc-clarity thin-wrappers)
check "§C12 flags a one-comparison arrow function" grep -q 'orders.ts:1: .*isPaid.*one comparison' <<< "$output"
check "§C12 flags a one-property-read function declared as a Ruby def" grep -q 'cart.rb:5: .*owner_name.*one property read' <<< "$output"
check "§C12 flags a block body that only passes its arguments on" grep -q 'orders.ts:3: .*loadOrder.*passing its arguments' <<< "$output"
check "§C12 flags a new file holding only a thin function" grep -q 'is-active.ts:2: .*the file holds only this function' <<< "$output"
check "§C12 passes a function that adds a rule (calculation, literal, format, default)" lacks 'orderTotal\|formatPrice\|defaultQty\|loadAll\|total_with_tax\|gift_label' "$output"
check "§C12 skips test files" lacks 'orders.test.ts' "$output"
touched_fixture="$tests_dir/sweeps/kc-clarity/thin-wrappers.touched"
touched_output=$(bash "$plugin_dir/skills/kc-clarity/scripts/thin-wrappers.sh" "$touched_fixture/input.diff" "$touched_fixture/repo")
check "§C12 flags a thin function in a file the diff only touches, and says the file holds only it" grep -q 'is-ready.ts:2: .*the file holds only this function' <<< "$touched_output"
check "§C12 does not say that of a touched file that holds other code too" lacks 'mixed.ts:1: .*holds only' "$touched_output"

check "§S15 box names component-file-exports.sh" box_names_sweep '§S15' 'component-file-exports\.sh' kc-structure
inline_output=$(bash "$plugin_dir/skills/kc-naming/scripts/and-or-chains.sh" "$tests_dir/sweeps/kc-naming/and-or-chains.inline-comparisons/input.diff")
check "§N2 flags a field compared with a constant as a ternary's test" grep -q "cart-badge.tsx:2: .*order.status === 'paid' ?" <<< "$inline_output"
check "§N2 flags a field compared with a constant passed as an argument" grep -q "cart-badge.tsx:4: .*setActive(tab !== 'home')" <<< "$inline_output"
check "§N2 flags the same in Ruby" grep -q "shipment.rb:5: .*deliver(shipment.carrier != :none)" <<< "$inline_output"
check "§N2 passes a comparison that is the whole test of an if, or a named boolean" lacks 'cart-badge.tsx:\(6\|8\)' "$inline_output"
output=$(run_sweep kc-structure component-file-exports)
for exported_name in formatPrice useWidgetSort PAGE_SIZE sortLabels Direction Mode; do
  check "§S15 flags the exported $exported_name in a component file" grep -q "$exported_name" <<< "$output"
done
check "§S15 passes components, prop types, a framework route file, tests and non-component files" lacks 'WidgetTable\|WidgetRow\|revalidate\|buildWidget\|sortWidgets' "$output"

check "§KZ6 box names unit surface growth" box_names_sweep '§KZ6' 'unit surface growth' kc-kaizen
output=$(run_sweep kc-kaizen unit-surface-growth)
check "§KZ6 flags a member added to an existing props type" grep -q 'Button.tsx:4: .*tone' <<< "$output"
check "§KZ6 flags a parameter added to an existing function" grep -q 'orders.rb:2: .*def total(order, currency)' <<< "$output"
check "§KZ6 passes a member of a type that is not props or options, an object literal after a props type, and a new file" lacks 'width\|size\|CardProps\|title' "$output"
check "§KZ6 passes a function whose signature changed without a new parameter" lacks 'def tax' "$output"

check "§FE3 box names drilled props" box_names_sweep '§FE3' 'drilled props' kc-staff-frontend-engineer
output=$(run_sweep kc-staff-frontend-engineer drilled-props)
check "§FE3 flags a prop handed on unchanged in two component files" grep -q 'OrderFooter.tsx:21: .*hasUnsavedNotes={hasUnsavedNotes}' <<< "$output"
check "§FE3 passes a renamed value (even in two files), a name passed in one file only, and tests" lacks 'onClose\|onSave\|currency\|OrderPage.test' "$output"

output=$(run_sweep kc-react pass-through-hooks)
check "§R12 flags a hook whose results only reach a child's props, through a derived value too" grep -q 'OrderPanel.tsx:2: .*useOrderReceipt' <<< "$output"
check "§R12 flags a hook left in place when the diff turns its own use into a prop" grep -q 'RefundPanel.tsx:2: .*useRefund' <<< "$output"
check "§R12 passes a hook the component reads itself" lacks useOrderTotals "$output"

output=$(run_sweep kc-simplicity near-copies)
check "§P1 flags a new test helper that near-copies an existing one" grep -q 'enableExpressShipping.ts:1: near copy of tests/enableGiftWrap.ts' <<< "$output"
check "§P1 passes a new file with no near copy" lacks formatOrderNumber "$output"

output=$(run_sweep kc-naming near-synonym-names)
check "§N14 flags names in one scope that share a word" grep -q 'hasPaymentError' <<< "$output"
check "§N14 passes a name sharing no word with its neighbours" lacks canCancel "$output"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

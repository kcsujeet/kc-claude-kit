#!/usr/bin/env bash
# Tests that each review sweep added for a box is named by that box and flags its fixture case:
# §R12 pass-through-hooks.sh, §P1 near-copies.sh, §N14 near-synonym-names.sh. The exact output of
# each sweep is held by run-sweeps.sh; this holds the box-to-sweep link and the case each catches.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/sweep-fixtures.sh
. "$tests_dir/lib/sweep-fixtures.sh"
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
  local topic=$1 sweep=${2%%.*} fixture="$fixtures_dir/$1/$2" repo_copy
  if [ -d "$fixture/repo" ]; then
    repo_copy="$work_dir/$2"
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

check "§R12 box names pass-through-hooks.sh" box_names_sweep '§R12' 'pass-through-hooks\.sh' react
check "§P1 box names near-copies.sh" box_names_sweep '§P1' 'near-copies\.sh' simplicity
check "§N14 box names near-synonym-names.sh" box_names_sweep '§N14' 'near-synonym-names\.sh' naming
check "§R22 box says a key must name data the write changes" box_names_sweep '§R22' 'each key names data the write changes' react
check "§R22 sweep line names cache-updates.sh" grep -qE '^- .cache-updates\.sh. \(§R22\)' "$plugin_dir/skills/react/SKILL.md"

check "§C12 box names thin-wrappers.sh" box_names_sweep '§C12' 'thin-wrappers\.sh' clarity
check "§C12 box fails a wrapper at any caller count" box_names_sweep '§C12' 'any caller count' clarity
check "§N2 box covers a constant comparison in a ternary test or call argument" box_names_sweep '§N2' 'ternary test or call argument' naming

output=$(run_sweep clarity thin-wrappers)
check "§C12 flags a one-comparison arrow function" grep -q 'orders.ts:1: .*isPaid.*one comparison' <<< "$output"
check "§C12 flags a one-property-read function declared as a Ruby def" grep -q 'cart.rb:5: .*owner_name.*one property read' <<< "$output"
check "§C12 flags a block body that only passes its arguments on" grep -q 'orders.ts:3: .*loadOrder.*passing its arguments' <<< "$output"
check "§C12 flags a new file holding only a thin function" grep -q 'is-active.ts:2: .*the file holds only this function' <<< "$output"
check "§C12 passes a function that adds a rule (calculation, literal, format)" lacks 'orderTotal\|formatPrice\|loadAll\|total_with_tax\|gift_label' "$output"
check "§C12 lists a default fallback for the reviewer to judge (built for recall)" grep -q 'defaultQty.*joined by and, or, ??' <<< "$output"
output=$(run_sweep clarity thin-wrappers.joined)
check "§C12 lists plain checks joined by && whose body starts on the next line" grep -q 'orders.ts:1: .*isShippable.*joined' <<< "$output"
check "§C12 lists plain checks joined by Ruby and/not" grep -q 'invoice.rb:2: .*overdue?.*joined' <<< "$output"
check "§C12 lists a block body of three joined comparisons" grep -q 'storefronts.ts:1: .*isOpen.*joined' <<< "$output"
check "§C12 passes arithmetic, a template and a ternary" lacks 'total\b.*joined\|label = \|openLabel' "$output"
check "§C12 box lets a hit be dismissed with a reason" box_names_sweep '§C12' 'dismissed with a reason' clarity
check "§P2 box names unused-options.sh" box_names_sweep '§P2' 'unused-options\.sh' simplicity
check "§I3 box names similar-locale-values.sh" box_names_sweep '§I3' 'similar-locale-values\.sh' i18n
check "§R39 box names hand-rolled-async-flags.sh" box_names_sweep '§R39' 'hand-rolled-async-flags\.sh' react
check "§R40 box names unstable-deps.sh" box_names_sweep '§R40' 'unstable-deps\.sh' react
check "§R41 box names repeated-jsx.sh" box_names_sweep '§R41' 'repeated-jsx\.sh' react
check "§R42 box names repeated-reads.sh" box_names_sweep '§R42' 'repeated-reads\.sh' react
check "§C16 box names raw-style-values.sh" box_names_sweep '§C16' 'raw-style-values\.sh' clarity
check "§R43 box names tooltip-focus.sh" box_names_sweep '§R43' 'tooltip-focus\.sh' react
check "§T21 box names in-repo-mocks.sh" box_names_sweep '§T21' 'in-repo-mocks\.sh' testing
check "§S4 box lets a project rule keep a hook that returns its query's result" box_names_sweep '§S4' 'unless a project rule makes that hook the way in' structure
check "§C12 skips test files" lacks 'orders.test.ts' "$output"
touched_fixture="$fixtures_dir/clarity/thin-wrappers.touched"
touched_output=$(bash "$plugin_dir/skills/clarity/scripts/thin-wrappers.sh" "$touched_fixture/input.diff" "$touched_fixture/repo")
check "§C12 flags a thin function in a file the diff only touches, and says the file holds only it" grep -q 'is-ready.ts:2: .*the file holds only this function' <<< "$touched_output"
check "§C12 does not say that of a touched file that holds other code too" lacks 'mixed.ts:1: .*holds only' "$touched_output"

check "§S15 box names component-file-exports.sh" box_names_sweep '§S15' 'component-file-exports\.sh' structure
check "§S24 box names default-exports.sh" box_names_sweep '§S24' 'default-exports\.sh' structure
output=$(run_sweep structure default-exports)
for hit in 'Card.tsx:3: export default Card' 'LabelAboveField.tsx:2' 'Tag.tsx:2: export { Tag as default }' "index.ts:1: export { default } from"; do
  check "§S24 lists $hit" grep -qF "$hit" <<< "$output"
done
check "§S24 lists an existing default in a touched file, and an added one" grep -q 'Card.tsx:3' <<< "$output"
check "§S24 leaves out a named export, a page file, a config file and a file the diff never touches" lacks 'Badge\|page.tsx\|vite.config\|Other.tsx' "$output"
inline_output=$(bash "$plugin_dir/skills/naming/scripts/and-or-chains.sh" "$fixtures_dir/naming/and-or-chains.inline-comparisons/input.diff")
check "§N2 flags a field compared with a constant as a ternary's test" grep -q "cart-badge.tsx:2: .*order.status === 'paid' ?" <<< "$inline_output"
check "§N2 flags a field compared with a constant passed as an argument" grep -q "cart-badge.tsx:4: .*setActive(tab !== 'home')" <<< "$inline_output"
check "§N2 flags the same in Ruby" grep -q "shipment.rb:5: .*deliver(shipment.carrier != :none)" <<< "$inline_output"
check "§N2 passes a comparison that is the whole test of an if, or a named boolean" lacks 'cart-badge.tsx:\(6\|8\)' "$inline_output"
output=$(run_sweep structure component-file-exports)
for exported_name in formatPrice useWidgetSort PAGE_SIZE sortLabels Direction Mode; do
  check "§S15 flags the exported $exported_name in a component file" grep -q "$exported_name" <<< "$output"
done
check "§S15 passes components, prop types, a framework route file, tests and non-component files" lacks 'WidgetTable\|WidgetRow\|revalidate\|buildWidget\|sortWidgets' "$output"

output=$(run_sweep react pass-through-hooks)
check "§R12 flags a hook whose results only reach a child's props, through a derived value too" grep -q 'OrderPanel.tsx:2: .*useOrderReceipt' <<< "$output"
check "§R12 flags a hook left in place when the diff turns its own use into a prop" grep -q 'RefundPanel.tsx:2: .*useRefund' <<< "$output"
check "§R12 passes a hook the component reads itself" lacks useOrderTotals "$output"

output=$(run_sweep simplicity near-copies)
check "§P1 flags a new test helper that near-copies an existing one" grep -q 'enableExpressShipping.ts:1: near copy of tests/enableGiftWrap.ts' <<< "$output"
check "§P1 passes a new file with no near copy" lacks formatOrderNumber "$output"

output=$(run_sweep naming near-synonym-names)
check "§N14 flags names in one scope that share a word" grep -q 'hasPaymentError' <<< "$output"
check "§N14 passes a name sharing no word with its neighbours" lacks canCancel "$output"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

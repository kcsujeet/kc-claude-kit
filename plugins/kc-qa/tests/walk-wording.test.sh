#!/usr/bin/env bash
# Tests that the walk wording in kc-qa:ui and kc-qa:ux names the dimensions check-walk-receipt.sh enforces
# beyond size, locale, print, data and exits: the entry contexts a screen opens from, the view closing
# or a second click while a write is in flight, and first use (kc-qa:ux §UX1, kc-qa:ui Step 4; the checker's
# own cases are kc-reviewer' check-walk-receipt.test.sh and select-topics.test.sh, kc-reviewer:code-review §G8).
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
topics_dir=$plugin_dir/../kc-reviewer
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }

ui_step=$(grep -n 'Walk narrow' "$plugin_dir/skills/ui/SKILL.md" | head -n 1 | cut -d: -f2-)
ux_box=$(grep -E '^- \[ \] §UX1 ' "$plugin_dir/skills/ux/SKILL.md")

check_has() {
  local label=$1 text=$2 pattern=$3
  if grep -Eiq -- "$pattern" <<< "$text"; then ok "$label"; else fail "$label"; fi
}

check_has "kc-qa:ui Step 4 names the entry contexts a screen opens from" "$ui_step" 'every context the screen opens from'
check_has "kc-qa:ui Step 4 names the write in flight" "$ui_step" 'in flight'
check_has "kc-qa:ui Step 4 names first use" "$ui_step" 'first use'
check_has "§UX1 names first use" "$ux_box" 'first use'
check_has "§UX1 names the view closed mid-action" "$ux_box" 'closed mid-action'
for dimension in entry in-flight first-use; do
  if grep -q "$dimension" "$topics_dir/scripts/check-walk-receipt.sh" && grep -q "$dimension" "$topics_dir/scripts/select-topics.sh"; then
    ok "the walk checker and the selector both know the $dimension dimension"
  else
    fail "the walk checker and the selector both know the $dimension dimension"
  fi
done

ui_skill=$plugin_dir/skills/ui/SKILL.md
check_has "kc-qa:ui Tools gives the walk order: the built-in pane first" "$(grep -n 'built-in browser pane' "$ui_skill" | head -n 1)" 'built-in browser pane when the session has one, fronted'
check_has "kc-qa:ui says headless is for measurements and video frames only" "$(grep -n 'Headless Playwright only' "$ui_skill" | head -n 1)" 'measurements and video frames, never a visible external browser'
check_has "kc-qa:ui says a walk is not delegated to a background agent" "$(grep -n 'never handed to a background agent' "$ui_skill" | head -n 1)" 'cannot drive the pane'
for box in §UI25 §UI26 §UI27; do
  check_has "kc-qa:ui has box $box" "$(grep -E "^- \\[ \\] $box " "$ui_skill")" "$box"
done
check_has "§UI26 names the shots field the receipt checker reads" "$(grep -E '^- \[ \] §UI26 ' "$ui_skill")" 'shots:'

echo "$failures failed"
[ "$failures" -eq 0 ]

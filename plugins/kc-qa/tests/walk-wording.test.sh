#!/usr/bin/env bash
# Tests that the walk wording in the ui and ux checklists of kc-qa:test-the-change names the dimensions check-walk-receipt.sh enforces
# beyond size, locale, print, data and exits: the entry contexts a screen opens from, the view closing
# or a second click while a write is in flight, and first use (§UX1, the ui checklist Step 4; the checker's
# own cases are kc-reviewer' check-walk-receipt.test.sh and select-topics.test.sh, kc-reviewer:code-review §G8).
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
topics_dir=$plugin_dir/../kc-reviewer
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }

ui_step=$(grep -n 'Walk narrow' "$plugin_dir/skills/test-the-change/references/ui.md" | head -n 1 | cut -d: -f2-)
ux_box=$(grep -E '^- \[ \] §UX1 ' "$plugin_dir/skills/test-the-change/references/ux.md")

check_has() {
  local label=$1 text=$2 pattern=$3
  if grep -Eiq -- "$pattern" <<< "$text"; then ok "$label"; else fail "$label"; fi
}

check_has "the ui checklist Step 4 names the entry contexts a screen opens from" "$ui_step" 'every context the screen opens from'
check_has "the ui checklist Step 4 names the write in flight" "$ui_step" 'in flight'
check_has "the ui checklist Step 4 names first use" "$ui_step" 'first use'
check_has "§UX1 names first use" "$ux_box" 'first use'
check_has "§UX1 names the view closed mid-action" "$ux_box" 'closed mid-action'
for dimension in entry in-flight first-use; do
  if grep -q "$dimension" "$topics_dir/scripts/check-walk-receipt.sh" && grep -q "$dimension" "$topics_dir/scripts/select-topics.sh"; then
    ok "the walk checker and the selector both know the $dimension dimension"
  else
    fail "the walk checker and the selector both know the $dimension dimension"
  fi
done

ui_checklist=$plugin_dir/skills/test-the-change/references/ui.md
check_has "the ui checklist Tools gives the walk order: the built-in pane first" "$(grep -n 'built-in browser pane' "$ui_checklist" | head -n 1)" 'built-in browser pane when the session has one, fronted'
check_has "the ui checklist says headless is for measurements and video frames only" "$(grep -n 'Headless Playwright only' "$ui_checklist" | head -n 1)" 'measurements and video frames, never a visible external browser'
check_has "the ui checklist says a walk is not delegated to a background agent" "$(grep -n 'never handed to a background agent' "$ui_checklist" | head -n 1)" 'cannot drive the pane'
for box in §UI25 §UI26 §UI27; do
  check_has "the ui checklist has box $box" "$(grep -E "^- \\[ \\] $box " "$ui_checklist")" "$box"
done
check_has "§UI26 names the shots field the receipt checker reads" "$(grep -E '^- \[ \] §UI26 ' "$ui_checklist")" 'shots:'

# --- one skill, kc-qa:test-the-change, picks the checklists by the change's surface -----------------------------------------------
test_skill=$plugin_dir/skills/test-the-change/SKILL.md
test_text=$(cat "$test_skill" 2>/dev/null || true)
for old in ui ux e2e; do
  if [ ! -e "$plugin_dir/skills/$old" ]; then ok "the old $old skill is gone"; else fail "the old $old skill is gone"; fi
  if [ -s "$plugin_dir/skills/test-the-change/references/$old.md" ] && [ -s "$plugin_dir/skills/test-the-change/references/$old-detail.md" ]; then ok "the $old checklist and its detail are references of kc-qa:test-the-change"; else fail "the $old checklist and its detail are references of kc-qa:test-the-change"; fi
  check_has "kc-qa:test-the-change picks the $old checklist" "$test_text" "references/$old\.md"
done
for surface in 'API' 'job' 'email' 'export'; do
  check_has "kc-qa:test-the-change has a short checklist for $surface" "$(grep -E '^## ' "$test_skill" 2>/dev/null || true)" "$surface"
done
for box in §QA1 §QA2 §QA3 §QA4 §QA5 §QA6; do
  check_has "kc-qa:test-the-change has box $box" "$(grep -E "^- \\[ \\] $box " "$test_skill" 2>/dev/null || true)" "$box"
done
check_has "the description keeps the old triggers" "$(sed -n 's/^description: //p' "$test_skill" 2>/dev/null || true)" 'check the UI.*easy to use.*end to end'

echo "$failures failed"
[ "$failures" -eq 0 ]

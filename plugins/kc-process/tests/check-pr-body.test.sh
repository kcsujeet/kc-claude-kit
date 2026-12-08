#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted text holds literal Markdown backticks, not expansions
# Tests scripts/check-pr-body.sh, the check behind kc-process:ready-for-human-review §H10: a long,
# file-listing, diff-restating or essay-style description, or one naming a merged PR as a
# dependency, fails; a short one passes; the hook denies `gh pr create|edit` with a failing body file.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/check-pr-body.sh"
require_jq

# A fake gh on PATH: #12 is merged, #13 is open; any other call fails.
mkdir -p "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "pr view 12 "*) echo MERGED ;;
  "pr view 13 "*) echo OPEN ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$work_dir/bin/gh"
export PATH="$work_dir/bin:$PATH"

# check_verdict <body-file>: pass or fail, with the output kept in last-output.
check_verdict() {
  if bash "$script" check "$1" > "$work_dir/last-output" 2>&1; then echo pass; else echo fail; fi
}
run_hook() {
  local output
  output=$(jq -cn --arg command "$1" --arg cwd "$work_dir" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, tool_input: {command: $command}}' | bash "$script")
  printf '%s' "$output" > "$work_dir/last-output"
  if printf '%s' "$output" | grep -q '"permissionDecision":"deny"'; then echo deny; else echo allow; fi
}

printf 'ABC-1\n\n## What changed\n- Shows the order total on the receipt.\n\n## How to test\n```bash\nnpm test\n```\n\n## Dependencies\n- Needs #13 first.\n' > "$work_dir/short.md"
expect_eq "§H10: a short description with a test command and an open dependency passes" pass "$(check_verdict "$work_dir/short.md")"

: > "$work_dir/long.md"
for n in $(seq 1 16); do printf -- '- point %s\n' "$n" >> "$work_dir/long.md"; done
expect_eq "§H10: more bullets than the cap fails" fail "$(check_verdict "$work_dir/long.md")"
expect_contains "the bullet cap is named" "16 bullets (cap 15)" "$(cat "$work_dir/last-output")"
expect_eq "§H10: the cap can be raised" pass "$(KC_PR_BODY_MAX_BULLETS=20 bash "$script" check "$work_dir/long.md" > /dev/null && echo pass || echo fail)"

printf '## Files\n- `app/orders/total.rb`: sums lines\n- app/orders/receipt.ts\n- `spec/orders/total_spec.rb`\n' > "$work_dir/paths.md"
expect_eq "§H10: a list of file paths fails" fail "$(check_verdict "$work_dir/paths.md")"
expect_contains "the path list is named" "a list of 3 file paths" "$(cat "$work_dir/last-output")"

printf '## Change\n```ruby\ndef total = lines.sum(&:price)\n```\n' > "$work_dir/code.md"
expect_eq "§H10: a source code block restating the diff fails" fail "$(check_verdict "$work_dir/code.md")"
printf '## Change\n```\n- old_total\n+ new_total\n```\n' > "$work_dir/plus-minus.md"
expect_eq "§H10: an unlabelled block of +/- lines fails" fail "$(check_verdict "$work_dir/plus-minus.md")"

printf '## What changed\n- Totals.\n\n## Risk\nLow, because the total was already summed.\n' > "$work_dir/risk.md"
expect_eq "§H10: a Risk section fails" fail "$(check_verdict "$work_dir/risk.md")"
printf "## Why it's safe\nNothing reads it yet.\n" > "$work_dir/safe.md"
expect_eq "§H10: a why-it's-safe section fails" fail "$(check_verdict "$work_dir/safe.md")"

printf '## Merge order\n1. #12\n2. this PR\n' > "$work_dir/merged-dep.md"
expect_eq "§H10: a merged PR listed as a dependency fails" fail "$(check_verdict "$work_dir/merged-dep.md")"
expect_contains "the merged PR is named" "#12 is listed as a dependency but is already merged" "$(cat "$work_dir/last-output")"
printf '## What changed\n- Follows up on #12.\n' > "$work_dir/merged-mention.md"
expect_eq "§H10: a merged PR mentioned outside the dependencies passes" pass "$(check_verdict "$work_dir/merged-mention.md")"
expect_eq "§H10: without gh the dependency part is skipped" pass "$(PATH=/usr/bin:/bin bash "$script" check "$work_dir/merged-dep.md" > /dev/null && echo pass || echo fail)"

expect_eq "hook: gh pr create with a failing body file is denied" deny "$(run_hook 'gh pr create --title T --body-file risk.md')"
expect_contains "the denial names §H10" "§H10" "$(cat "$work_dir/last-output")"
expect_eq "hook: gh pr edit -F with a failing body file is denied" deny "$(run_hook 'gh pr edit 7 -F code.md')"
expect_eq "hook: a passing body file is allowed" allow "$(run_hook 'gh pr create --title T --body-file short.md')"
expect_eq "hook: an inline body is not read" allow "$(run_hook 'gh pr create --title T --body "## Risk"')"
expect_eq "hook: other commands pass" allow "$(run_hook 'gh pr view 7 --body-file risk.md')"
expect_eq "hook: a missing body file is not blocked" allow "$(run_hook 'gh pr edit 7 --body-file gone.md')"

finish

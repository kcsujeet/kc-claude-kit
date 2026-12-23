#!/usr/bin/env bash
# Tests scripts/check-lesson-proof.sh in a throwaway repo: a rule file that grows fails unless the
# description names, on a `held-by:` line, a test or eval file the change adds lines to; a reword, a
# removal and a change to no rule pass.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/check-lesson-proof.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
passes=0
failures=0

pass() { echo "ok   $1"; passes=$((passes + 1)); }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# Runs the check on the current branch against main, with an optional description, and checks its
# verdict; its output is kept in $last_output for the cases that read it.
last_output=""
expect_verdict() {
  local expectation=$1 label=$2 body=${3:-} actual=pass
  if [ -n "$body" ]; then
    printf '%s\n' "$body" > "$repo/.body"
    last_output=$(cd "$repo" && bash "$script" main --body-file .body) || actual=fail
  else
    last_output=$(cd "$repo" && bash "$script" main) || actual=fail
  fi
  if [ "$actual" = "$expectation" ]; then pass "$label"; else fail "$label (expected $expectation, got $actual)"; fi
}

expect_output() {
  local label=$1 expected_text=$2
  case "$last_output" in
    *"$expected_text"*) pass "$label" ;;
    *) fail "$label (no \"$expected_text\" in: $last_output)" ;;
  esac
}

# Runs the check with <args> and checks it exits 2, as a usage error does.
expect_exit_2() {
  local label=$1 status=0
  shift
  (cd "$repo" && bash "$script" "$@" >/dev/null 2>"$repo/.stderr") || status=$?
  if [ "$status" -eq 2 ]; then pass "$label"; else fail "$label (exit $status)"; fi
}

commit_change() {
  rm -f "$repo/.body" "$repo/.stderr"
  git -C "$repo" add -A
  git -C "$repo" -c user.name=t -c user.email=t@example.test commit -q -m "$1"
}

create_branch() { git -C "$repo" checkout -q main && git -C "$repo" checkout -q -b "$1"; }

# Writes <text> to <path> in the repo, making its folder.
write_repo_file() { mkdir -p "$(dirname "$repo/$1")" && printf '%b' "$2" > "$repo/$1"; }

skill=plugins/shop/skills/checkout/SKILL.md
git -C "$repo" init -q -b main
write_repo_file "$skill" 'A total includes tax.\n'
write_repo_file plugins/shop/skills/checkout/references/rounding.md 'Round half up.\nRefunds round down.\n'
write_repo_file plugins/shop/agents/totals.md 'Check totals.\n'
write_repo_file plugins/shop/rules/code.md 'Name things well.\n'
write_repo_file plugins/shop/tests/old.test.sh 'grep tax\ngrep total\n'
commit_change base

create_branch nothing
expect_verdict pass "nothing changed"

create_branch no-rule
write_repo_file CHANGELOG.md '- notes\n'
commit_change "changelog only"
expect_verdict pass "a change to no rule"

for rule in skills/checkout/SKILL.md skills/checkout/references/rounding.md agents/totals.md rules/code.md 'skills/café/SKILL.md' 'skills/gift cards/SKILL.md'; do
  create_branch "alone-$(tr -c 'a-zA-Z0-9\n' - <<< "$rule")"
  mkdir -p "$(dirname "$repo/plugins/shop/$rule")"
  echo "and more" >> "$repo/plugins/shop/$rule"
  commit_change "edit $rule"
  expect_verdict fail "$rule grows alone"
  expect_output "the failure names $rule" "plugins/shop/$rule (gains 1 lines, loses 0)"
done
expect_output "it asks what holds the text" "held-by: <path>"

for proof in plugins/shop/evals/totals/case.yaml plugins/shop/tests/totals.test.sh scripts/tests/totals.test.sh; do
  create_branch "with-${proof//\//-}"
  echo "Include shipping." >> "$repo/$skill"
  write_repo_file "$proof" 'shipping\n'
  commit_change "rule with $proof"
  expect_verdict fail "$proof beside the rule, not named"
  expect_verdict pass "$proof named as the holder" "held-by: $proof"
  expect_output "the holder is echoed" "held by: $proof"
done
expect_verdict pass "a held-by path in backticks, any case, with a carriage return" $'Held-By: `scripts/tests/totals.test.sh`\r'
expect_verdict fail "a held-by file the change does not touch" 'held-by: plugins/shop/tests/old.test.sh'
expect_output "it names the file" "not test or eval files the change adds lines to: plugins/shop/tests/old.test.sh"
expect_verdict fail "one good holder beside one the change does not touch" $'held-by: scripts/tests/totals.test.sh\nheld-by: plugins/shop/tests/old.test.sh'
expect_verdict fail "a held-by that names a rule file" "held-by: $skill"
expect_verdict fail "a held-by with no path" 'held-by:'
expect_verdict fail "a held-by inside a sentence" 'It is held-by: scripts/tests/totals.test.sh'

create_branch proof-script
echo "Include shipping." >> "$repo/$skill"
write_repo_file plugins/shop/scripts/total.sh 'echo total\n'
commit_change "rule with an untested script"
expect_verdict fail "a script is not a test" 'held-by: plugins/shop/scripts/total.sh'

create_branch proof-deleted
echo "Include shipping." >> "$repo/$skill"
git -C "$repo" rm -q plugins/shop/tests/old.test.sh
commit_change "a test deleted beside it"
expect_verdict fail "a deleted test is not proof" 'held-by: plugins/shop/tests/old.test.sh'

create_branch proof-shrunk
echo "Include shipping." >> "$repo/$skill"
write_repo_file plugins/shop/tests/old.test.sh 'grep tax\n'
commit_change "a test that only loses a line"
expect_verdict fail "a test that only loses lines is not proof" 'held-by: plugins/shop/tests/old.test.sh'

create_branch proof-renamed
echo "Include shipping." >> "$repo/$skill"
git -C "$repo" mv plugins/shop/tests/old.test.sh plugins/shop/tests/renamed.test.sh
commit_change "a test only renamed"
expect_verdict fail "a test that is only renamed is not proof" 'held-by: plugins/shop/tests/renamed.test.sh'
echo "grep shipping" >> "$repo/plugins/shop/tests/renamed.test.sh"
commit_change "and it gains a case"
expect_verdict pass "a renamed test that gains lines is proof" 'held-by: plugins/shop/tests/renamed.test.sh'

create_branch beside-a-removal
echo "Include shipping." >> "$repo/$skill"
write_repo_file plugins/shop/skills/checkout/references/rounding.md 'Round half up.\n'
commit_change "one rule file grows, another shrinks"
expect_verdict fail "another file's removals do not pay for new text"
expect_output "it names the file that grew" "$skill (gains 1 lines, loses 0)"

create_branch wording
write_repo_file "$skill" 'A total always includes tax.\n'
write_repo_file plugins/shop/skills/checkout/references/rounding.md 'Round half up.\n'
commit_change "a reword and a removal"
expect_verdict pass "a reword and a removal need no holder"

create_branch moved
git -C "$repo" mv plugins/shop/rules/code.md plugins/shop/rules/names.md
commit_change "a rules page only renamed"
expect_verdict pass "a rule file that only moves gains nothing"
echo "Name units." >> "$repo/plugins/shop/rules/names.md"
commit_change "and it grows"
expect_verdict fail "a rule file that moves and grows"
expect_output "it names the new path" "plugins/shop/rules/names.md (gains 1 lines, loses 0)"

create_branch list-lines
printf -- '-- a dash line\n++ a plus line\n' >> "$repo/$skill"
commit_change "lines that look like diff headers"
expect_verdict fail "lines that look like diff headers count"
expect_output "both are counted" "(gains 2 lines, loses 0)"

create_branch blank-lines
printf '\n\n' >> "$repo/$skill"
commit_change "blank lines"
expect_verdict pass "blank lines are not text"

expect_exit_2 "an unreadable description exits 2" main --body-file no-such.md
expect_exit_2 "no arguments exit 2"
expect_exit_2 "--body-file with no value exits 2" main --body-file
expect_exit_2 "an unknown flag exits 2" main --unknown

# The base moving on after the branch was cut changes nothing the branch did.
create_branch base-moves-on
write_repo_file CHANGELOG.md '- notes\n'
commit_change "changelog only"
git -C "$repo" checkout -q main
echo "Round to the cent." >> "$repo/$skill"
commit_change "a rule edited on main after the branch"
git -C "$repo" checkout -q base-moves-on
expect_verdict pass "a rule edited on the base after the branch is not the branch's change"

git -C "$repo" checkout -q --orphan unrelated
git -C "$repo" rm -rqf .
write_repo_file README.md 'Another project.\n'
commit_change "a history that shares no commit with main"
expect_exit_2 "a head that shares no commit with the base exits 2" main
if grep -q "share no commit" "$repo/.stderr"; then pass "it says why"; else fail "it says why"; fi

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

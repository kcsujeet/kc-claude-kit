#!/usr/bin/env bash
# Tests skeptic-units.sh (kc-reviewer:skeptic, §SK1): `list` names every unit the diff adds (a file,
# function, hook, component, constant, test, config key), every existing unit that grew and every existing
# file it touches, a one-expression helper in its own file included; `check` fails a SKEPTIC: block that
# leaves a listed unit without `keep: <reason>` or a finding.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
fixture="$tests_dir/fixtures/skeptic-units"
script="$(dirname "$tests_dir")/scripts/skeptic-units.sh"
agent="$(dirname "$tests_dir")/agents/skeptic.md"

units=$(bash "$script" list "$fixture/input.diff" "$fixture/repo")
expect_contains "§SK1 lists the one-expression helper's own new file" "new file web/src/utils/messages.ts" "$units"
expect_contains "§SK1 lists the one-expression helper itself" "new function web/src/utils/messages.ts:1 isAiReplyPending" "$units"
expect_contains "§SK1 lists a new constant in an existing component file" "new constant web/src/components/MessageRow.tsx:8 MAX_PREVIEW" "$units"
expect_contains "§SK1 lists a new test" "new test web/src/components/MessageRow.test.tsx:1 shows the pending badge" "$units"
expect_contains "§SK1 lists a config key added to an existing config file" "new config config/settings.json:3 aiReplyPoll" "$units"
expect_contains "§SK7 lists a prop added to an existing props type" "grew web/src/components/MessageRow.tsx:5" "$units"
expect_contains "§SK7 lists the existing file the change touches" "touched web/src/components/MessageRow.tsx" "$units"
expect_not_contains "§SK7 a new file is not listed as touched" "touched web/src/utils/messages.ts" "$units"
expect_eq "§SK1 reads the diff from stdin" "$units" "$(bash "$script" list - "$fixture/repo" < "$fixture/input.diff")"

# --- check: each unit is answered by its kind (L5), orphans (L11), shared owner (L12), job and wheel (L13) ---------
# Prints the keep: reason that answers <unit> with every answer its kind asks.
build_real_answers() {
  case "$1" in
    "new file "*) echo "needed: the row badge breaks without it; exists: searched helpers and the UI library, 0 hits; home: it is about message state, as its folder is; scale: a second message helper joins this file, not a new one" ;;
    new\ *) echo "needed: the badge it renders disappears without it; exists: searched the repo and libraries, 2 hits, none fit" ;;
    grew\ * | touched\ *) echo "shared owner: no shared piece is missing this, 3 users read" ;;
    *) echo "needed: the export job still imports it by path" ;;
  esac
}
good_job="shows a pending badge on a message row while a reply is being written"
good_wheel="- searched routes, helpers and libraries for a pending state: 0 hits, nothing already does this job"
# write_block <file> [<job>] [<wheel line>]: a full block, every unit answered.
write_block() {
  local file=$1 job=${2-$good_job} wheel=${3-$good_wheel} unit
  {
    printf 'SKEPTIC:\n'
    [ -z "$job" ] || printf 'JOB: %s\n' "$job"
    printf 'WHEEL:\n'
    [ -z "$wheel" ] || printf '%s\n' "$wheel"
    printf 'UNITS:\n'
    while IFS= read -r unit; do printf -- '- %s: keep: %s\n' "$unit" "$(build_real_answers "$unit")"; done <<< "$units"
    printf 'FINDINGS:\n- none\n'
  } > "$file"
}
check_block() { bash "$script" check "$1" "$fixture/input.diff" "$fixture/repo" 2>&1 && echo passed || echo failed; }
block="$work_dir/skeptic.txt"
write_block "$block"
expect_eq "§SK1 a block answering every unit by its kind, with a job and a wheel, passes" passed "$(check_block "$block" | tail -n 1)"
grep -v 'isAiReplyPending' "$block" > "$work_dir/missing.txt"
output=$(check_block "$work_dir/missing.txt")
expect_eq "§SK1 a block missing the one-expression helper fails" failed "$(printf '%s\n' "$output" | tail -n 1)"
expect_contains "§SK1 it names the missing unit" "new function web/src/utils/messages.ts:1 isAiReplyPending" "$output"
sed 's/^- \(new function [^:]*:1 isAiReplyPending\): keep: .*/- \1: finding: one expression in its own file; inline it at both callers/' "$block" > "$work_dir/finding.txt"
expect_eq "§SK1 a finding answers the unit" passed "$(check_block "$work_dir/finding.txt" | tail -n 1)"
sed 's/^- \(new function [^:]*:1 isAiReplyPending\): keep: .*/- \1: keep: fine/' "$block" > "$work_dir/one-word.txt"
expect_eq "§SK1 a keep: reason with no answers does not answer the unit" failed "$(check_block "$work_dir/one-word.txt" | tail -n 1)"

# A stock reason does not answer (L5: a helper kept on "used by several callers").
sed 's/^- \(new function [^:]*:1 isAiReplyPending\): keep: .*/- \1: keep: needed: used by several callers and holds shared knowledge; exists: searched the repo, 2 hits, none fit/' "$block" > "$work_dir/stock.txt"
stock_output=$(check_block "$work_dir/stock.txt")
expect_eq "L5 a stock needed: reason fails" failed "$(printf '%s\n' "$stock_output" | tail -n 1)"
expect_contains "L5 the refusal names the stock reason" "a stock reason" "$stock_output"
# The same file with each answer its kind asks left out fails.
file_unit="new file web/src/utils/messages.ts"
for label in needed exists home scale; do
  grep -vF -- "- $file_unit: keep:" "$block" > "$work_dir/no-$label.txt"
  printf -- '- %s: keep: %s\n' "$file_unit" "$(build_real_answers "$file_unit" | sed -E "s/; $label: [^;]*//; s/^$label: [^;]*; //")" >> "$work_dir/no-$label.txt"
  expect_eq "L5 a new file with no $label: answer fails" failed "$(check_block "$work_dir/no-$label.txt" | tail -n 1)"
done
sed 's/exists: searched helpers and the UI library, 0 hits/exists: searched helpers and the UI library, none/' "$block" > "$work_dir/no-count.txt"
expect_eq "L5 an exists: answer with no hit count fails" failed "$(check_block "$work_dir/no-count.txt" | tail -n 1)"
sed 's/home: it is about message state, as its folder is/home: fine/' "$block" > "$work_dir/short-home.txt"
expect_eq "§SK4 L5 a home: answer under three words fails" failed "$(check_block "$work_dir/short-home.txt" | tail -n 1)"
# A new unit that is not a file needs only needed and exists.
sed 's/^\(- new constant [^:]*:[0-9]* MAX_PREVIEW\): keep: .*/\1: keep: needed: the preview cut-off breaks without it; exists: searched the theme, 1 hit, not the same/' "$block" > "$work_dir/constant.txt"
expect_eq "L5 a new constant needs only needed and exists" passed "$(check_block "$work_dir/constant.txt" | tail -n 1)"

# L12: a touched or grew unit needs a shared-owner answer.
sed 's/^\(- touched web\/src\/components\/MessageRow.tsx\): keep: .*/\1: keep: gains one import and one render of the badge/' "$block" > "$work_dir/no-owner.txt"
owner_output=$(check_block "$work_dir/no-owner.txt")
expect_eq "L12 a touched unit with no shared owner: answer fails" failed "$(printf '%s\n' "$owner_output" | tail -n 1)"
expect_contains "L12 the refusal asks for the shared owner" "no shared owner: answer" "$owner_output"
sed 's/shared owner: no shared piece is missing this, 3 users read/shared owner: stock/' "$block" > "$work_dir/stock-owner.txt"
expect_eq "L12 a one-word shared owner answer fails" failed "$(check_block "$work_dir/stock-owner.txt" | tail -n 1)"

# L13: the job is plain words, and the wheel lists searches with a verdict.
write_block "$work_dir/no-job.txt" ""
expect_eq "§SK9 L13 a block with no JOB: fails" failed "$(check_block "$work_dir/no-job.txt" | tail -n 1)"
write_block "$work_dir/code-job.txt" "adds isAiReplyPending to messages.ts and calls it from MessageRow"
job_output=$(check_block "$work_dir/code-job.txt")
expect_eq "L13 a JOB: with code identifiers fails" failed "$(printf '%s\n' "$job_output" | tail -n 1)"
expect_contains "L13 the refusal says plain words" "plain words only" "$job_output"
write_block "$work_dir/short-job.txt" "adds a badge"
expect_eq "L13 a JOB: under five words fails" failed "$(check_block "$work_dir/short-job.txt" | tail -n 1)"
write_block "$work_dir/no-wheel.txt" "$good_job" ""
expect_eq "L13 a WHEEL: with no search fails" failed "$(check_block "$work_dir/no-wheel.txt" | tail -n 1)"
write_block "$work_dir/stock-wheel.txt" "$good_job" "- searched the repo: nothing found"
expect_eq "L13 a wheel search with a stock verdict and no count fails" failed "$(check_block "$work_dir/stock-wheel.txt" | tail -n 1)"
write_block "$work_dir/reuse.txt" "$good_job" "- searched routes and libraries: 1 hit, reuse src/lib/badges.ts already does this job"
expect_eq "L13 a real hit with no reuse finding fails" failed "$(check_block "$work_dir/reuse.txt" | tail -n 1)"
sed 's|^- none$|- src/lib/badges.ts:L1 (§SK2) reuse: src/lib/badges.ts already does this. FIX: call it.|' "$work_dir/reuse.txt" > "$work_dir/reuse-finding.txt"
expect_eq "L13 a real hit with a reuse finding naming it passes" passed "$(check_block "$work_dir/reuse-finding.txt" | tail -n 1)"
write_block "$work_dir/new-job.txt" "$good_job" "- searched routes, helpers and libraries for a pending state: 0 hits, no route or helper does this job"
expect_eq "L13 a genuinely new job passes with searches that found nothing" passed "$(check_block "$work_dir/new-job.txt" | tail -n 1)"

# --- check-simplicity (L5): the same unit list, three answers each ----------------------------------------------
simple_answers="simplest: a plain comparison in place, kept as the form it is; one caller: two callers pass it, searched 2 call sites; built-in: searched the theme and library, 0 hits for a pending state"
{
  printf 'TOPIC: simplicity\nSTATUS: PASS\nUNITS:\n'
  while IFS= read -r unit; do printf -- '- %s: %s\n' "$unit" "$simple_answers"; done <<< "$units"
  printf 'BOXES:\n'
} > "$work_dir/simplicity.txt"
check_simplicity() { bash "$script" check-simplicity "$1" "$fixture/input.diff" "$fixture/repo" 2>&1 && echo passed || echo failed; }
expect_eq "L5 a simplicity block with three answers per unit passes" passed "$(check_simplicity "$work_dir/simplicity.txt" | tail -n 1)"
grep -v 'isAiReplyPending' "$work_dir/simplicity.txt" > "$work_dir/simplicity-missing.txt"
expect_eq "L5 a simplicity block missing a unit fails" failed "$(check_simplicity "$work_dir/simplicity-missing.txt" | tail -n 1)"
for label in "simplest" "one caller" "built-in"; do
  sed -E "s/; $label: [^;]*//; s/: $label: [^;]*; /: /" "$work_dir/simplicity.txt" > "$work_dir/simplicity-no.txt"
  expect_eq "L5 a simplicity block with no $label: answer fails" failed "$(check_simplicity "$work_dir/simplicity-no.txt" | tail -n 1)"
done
sed 's/one caller: two callers pass it, searched 2 call sites/one caller: used by several callers/' "$work_dir/simplicity.txt" > "$work_dir/simplicity-stock.txt"
expect_eq "L5 a stock one-caller answer fails" failed "$(check_simplicity "$work_dir/simplicity-stock.txt" | tail -n 1)"
sed 's/built-in: searched the theme and library, 0 hits for a pending state/built-in: searched the theme and library for a pending state/' "$work_dir/simplicity.txt" > "$work_dir/simplicity-count.txt"
expect_eq "L5 a built-in answer with no hit count fails" failed "$(check_simplicity "$work_dir/simplicity-count.txt" | tail -n 1)"

# --- orphans (L11) are listed and need an answer -------------------------------------------------------------------
orphan_repo=$work_dir/orphan-repo
mkdir -p "$orphan_repo/src/lib" "$orphan_repo/src/pages"
git init -q -b main "$orphan_repo"
printf 'export const cornerRadius = 4\n' > "$orphan_repo/src/lib/cornerRadius.ts"
printf 'import { cornerRadius } from "../lib/cornerRadius"\nexport const Gallery = () => cornerRadius\n' > "$orphan_repo/src/pages/Gallery.tsx"
git -C "$orphan_repo" add -A
run_git_in "$orphan_repo" commit -q -m base
printf 'export const Gallery = () => 4\n' > "$orphan_repo/src/pages/Gallery.tsx"
git -C "$orphan_repo" add -A
run_git_in "$orphan_repo" commit -q -m change
git -C "$orphan_repo" diff HEAD~1 HEAD > "$work_dir/orphan.diff"
orphan_units=$(bash "$script" list "$work_dir/orphan.diff" "$orphan_repo")
expect_contains "L11 a module that lost its last import is a unit" "orphan src/lib/cornerRadius.ts" "$orphan_units"
printf 'SKEPTIC:\nJOB: %s\nWHEEL:\n%s\nUNITS:\n' "$good_job" "$good_wheel" > "$work_dir/orphan-block.txt"
while IFS= read -r unit; do printf -- '- %s: keep: %s\n' "$unit" "$(build_real_answers "$unit")"; done <<< "$orphan_units" >> "$work_dir/orphan-block.txt"
printf 'FINDINGS:\n- none\n' >> "$work_dir/orphan-block.txt"
expect_eq "L11 the orphan answered with who still needs it passes" passed "$(bash "$script" check "$work_dir/orphan-block.txt" "$work_dir/orphan.diff" "$orphan_repo" > /dev/null 2>&1 && echo passed || echo failed)"
sed 's/^\(- orphan [^:]*\): keep: .*/\1: keep: looks fine/' "$work_dir/orphan-block.txt" > "$work_dir/orphan-unanswered.txt"
expect_eq "L11 the orphan with no needed: answer fails" failed "$(bash "$script" check "$work_dir/orphan-unanswered.txt" "$work_dir/orphan.diff" "$orphan_repo" > /dev/null 2>&1 && echo passed || echo failed)"
sed 's/^\(- orphan [^:]*\): keep: .*/\1: finding: nothing imports it now; delete it and its test/' "$work_dir/orphan-block.txt" > "$work_dir/orphan-finding.txt"
expect_eq "L11 the orphan with a delete finding passes" passed "$(bash "$script" check "$work_dir/orphan-finding.txt" "$work_dir/orphan.diff" "$orphan_repo" > /dev/null 2>&1 && echo passed || echo failed)"
expect_eq "a missing block file is a usage error" 2 "$(bash "$script" check "$work_dir/none.txt" "$fixture/input.diff" "$fixture/repo" >/dev/null 2>&1; echo $?)"
expect_eq "an unknown mode is a usage error" 2 "$(bash "$script" count "$fixture/input.diff" >/dev/null 2>&1; echo $?)"

# The agent and the skill hold the box ids the script serves, and the reuse and wrapper rules moved from simplicity.
expect_contains "§SK2 the agent searches before a new unit is kept (existing-matches.sh)" "existing-matches.sh" "$(cat "$agent")"
expect_contains "§SK2 the agent runs same-field-types.sh and wrapped-imports.sh" "wrapped-imports.sh" "$(grep same-field-types.sh "$agent")"
expect_contains "§SK2 a wrapper around one plain expression fails at any caller count" "any caller count" "$(cat "$agent")"
expect_contains "§SK5 the agent never reads the author's notes" "author's notes" "$(cat "$agent")"


# A diff that lists no unit has nothing to answer: its block passes, and the block's own lines are not units.
: > "$work_dir/empty.diff"
printf 'SKEPTIC:\nJOB: %s\nWHEEL:\n%s\nUNITS:\nFINDINGS:\n- none\n' "$good_job" "$good_wheel" > "$work_dir/empty-block.txt"
expect_eq "a diff with no unit passes with an empty UNITS: list" passed "$(bash "$script" check "$work_dir/empty-block.txt" "$work_dir/empty.diff" "$fixture/repo" > /dev/null 2>&1 && echo passed || echo failed)"


# --- where the lessons are held in text ---------------------------------------------------------------------------------
plugins_dir=$(dirname "$(dirname "$tests_dir")")
expect_eq "L5 the skeptic no longer holds the one-caller and simplest-form boxes" "" "$(grep -E 'SK3|SK6' "$agent" || true)"
expect_contains "L5 the skeptic asks shared owner, home and scale" "shared owner" "$(cat "$agent")"
expect_eq "L5 skeptic.md stays within the agent size limit" ok "$([ "$(wc -c < "$agent")" -le 8000 ] && echo ok || echo too-big)"
expect_contains "L5 the simplicity topic holds the per-unit answers box" "§P20" "$(cat "$plugins_dir/kc-handbook/skills/simplicity/SKILL.md")"
expect_contains "L5 the review dispatch gives the simplicity topic units.txt" "units.txt" "$(cat "$plugins_dir/kc-reviewer/skills/code-review/SKILL.md")"
expect_contains "L13 the skeptic starts from wheel-leads.sh" "wheel-leads.sh" "$(cat "$agent")"
expect_contains "L11 the skeptic lists orphans" "orphan" "$(cat "$agent")"
expect_contains "N2 the correctness detail asks what else does this the same way" "What else does this the same way?" "$(cat "$plugins_dir/kc-handbook/skills/correctness/references/detail.md")"

finish

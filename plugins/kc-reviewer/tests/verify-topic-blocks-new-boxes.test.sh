#!/usr/bin/env bash
# Tests that the block checker requires a verdict for each handbook box added from one look-back: testing §T22
# (shared options tested with odd inputs), structure §S24 (default exports), correctness §B22 (turning work off
# turns off its in-progress state) and §B17 (shared lists live in one place). Each box is read from the real
# kc-handbook checklist: a block grading every other box but that one fails with "has no verdict for <id>",
# and the box's own line is there with its key words.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/verify-topic-blocks.sh"
handbook="$(dirname "$tests_dir")/../kc-handbook/skills"

repo="$work_dir/repo"
git init -q -b main "$repo"
mkdir -p "$repo/src"
printf 'export const a = 1\n' > "$repo/src/field.ts"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m base
base=$(run_git_in "$repo" rev-parse HEAD)
printf 'export const a = 1\nexport const b = 2\n' > "$repo/src/field.ts"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m change
head_sha=$(run_git_in "$repo" rev-parse HEAD)
short_sha=$(run_git_in "$repo" rev-parse --short "$head_sha")
round="$work_dir/round"
mkdir -p "$round/verdicts"
run_git_in "$repo" diff --src-prefix=a/ --dst-prefix=b/ "$base" "$head_sha" > "$round/review.diff"
run_git_in "$repo" diff --name-only "$base" "$head_sha" > "$round/changed-files.txt"
printf 'HEAD_SHA=%s\nBASE=%s\n' "$head_sha" "$base" > "$round/meta.env"

# write_block <topic> [<id to leave out>]: every box of the real checklist graded, tests line for testing.
write_block() {
  local topic=$1 skip=${2:-} id
  {
    printf 'TOPIC: %s\nSTATUS: PASS\n' "$topic"
    [ "$topic" != testing ] || printf 'tests: bash t.sh exit 0\n'
    printf 'BOXES:\n'
    while IFS= read -r id; do
      [ "$id" = "$skip" ] || printf -- '- [PASS] %s: read src/field.ts:2@%s and found nothing to fix\n' "$id" "$short_sha"
    done < <(grep -oE '^- \[ \] §[A-Z]+[0-9]+' "$handbook/$topic/SKILL.md" | sed 's/^- \[ \] //')
    printf 'FINDINGS:\n- none\n'
  } > "$round/verdicts/$topic.txt"
}
verify() {
  KC_TOPIC_CHECKLIST_ROOT=$handbook bash "$script" --own-block --topics "$1" "$round" "$repo" 2>&1 || true
}

check_box() {
  local topic=$1 id=$2 words=$3 out
  expect_contains "$id box is in the $topic checklist with its key words" "$words" "$(grep -E "^- \[ \] $id " "$handbook/$topic/SKILL.md" || true)"
  write_block "$topic" "$id"
  out=$(verify "$topic")
  expect_contains "$id a block with no verdict for it fails" "TOPIC: $topic has no verdict for ${id#§}: grade every box of its checklist" "$out"
  write_block "$topic"
  out=$(verify "$topic")
  expect_not_contains "$id a block that grades it raises no missing-verdict problem" "has no verdict for" "$out"
}

check_box testing '§T22' 'no id, no label, native mode'
check_box structure '§S24' 'default-exports.sh'
check_box correctness '§B22' 'in-progress state'
check_box correctness '§B17' 'lives in one place'

finish

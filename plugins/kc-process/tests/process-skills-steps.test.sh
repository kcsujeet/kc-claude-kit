#!/usr/bin/env bash
# Checks the shape of every process and review skill: numbered steps, a checklist that carries the
# box ids other files cite, the long wording in references/detail.md, and a SKILL.md small enough to
# load whole (at most 2,100 words). A skill that grows back into prose, or loses a box id, fails here.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugins_root=$(cd "$tests_dir/../.." && pwd)

failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
max_words=2100

# check_skill <plugin> <skill> <box ids>...
check_skill() {
  local plugin=$1 skill=$2 id dir file words
  shift 2
  dir="$plugins_root/$plugin/skills/$skill"
  file="$dir/SKILL.md"
  [ -f "$file" ] || { fail "$skill: no SKILL.md"; return; }
  ls "$dir"/references/*detail.md > /dev/null 2>&1 || fail "$skill: no references/detail.md (or <topic>-detail.md) for the long wording"
  words=$(wc -w < "$file")
  [ "$words" -le "$max_words" ] || fail "$skill: SKILL.md is $words words, over $max_words; move wording to references/detail.md"
  grep -q '^1\. ' "$file" || fail "$skill: no numbered steps"
  grep -qE '^## (Review |Topic |Investigation )?[Cc]hecklist' "$file" || fail "$skill: no checklist section"
  for id in "$@"; do
    grep -qE "^- \[ \] $id( |\$)" "$file" || fail "$skill: box $id is missing from the checklist"
  done
}

# check_reference <plugin> <skill> <reference> <box ids>...: a reference of a skill that picks its checklists by surface
check_reference() {
  local plugin=$1 skill=$2 reference=$3 id
  shift 3
  for id in "$@"; do
    grep -qE "^- \[ \] $id( |\$)" "$plugins_root/$plugin/skills/$skill/references/$reference.md" || fail "$skill $reference: box $id is missing from the checklist"
  done
}

ids() { local prefix=$1 count=$2 i; for i in $(seq 1 "$count"); do printf '%s%s ' "$prefix" "$i"; done; }

# shellcheck disable=SC2046 # ids prints one word per box id
{
  check_skill kc-engineer assess §AS2 §AS3 §AS4 §AS5 §AS6 §AS7 §AS8 §AS9
  check_skill kc-engineer reproduce-the-issue §RP1 §RP2 §RP3
  check_skill kc-process look-back $(ids §LB 8)
  check_skill kc-process clean-up $(ids §CU 7)
  check_skill kc-engineer investigate $(ids §INV 9)
  check_skill kc-engineer shape-the-change §SH1 §SH2 §SH3 §SH4 §SH5 §SH6 §SH7 §SH8 §SH9 §SH10 §SH11 §SH12 §SH13 §SH14 §SH15 §SH16 §SH17 §SH18 §SH19 §SH20 §SH21
  check_skill kc-engineer staff-frontend-engineer §FE1 §FE2 §FE3 §FE4 §FE5 §FE6
  check_skill kc-engineer staff-rails-engineer §SR1 §SR2 §SR3 §SR4
  check_skill kc-process do-a-task §DT1 §DT2 §DT3 §DT4 §DT5 §DT6 §DT7 §DT8 §DT9 §DT10 §DT11 §DT12
  check_skill kc-engineer check-claims $(ids §CL 6)
  check_skill kc-process delegate $(ids §D 2)
  check_skill kc-qa test-the-change $(ids §QA 6)
  check_reference kc-qa test-the-change ui $(ids §UI 27)
  check_reference kc-qa test-the-change e2e $(ids §EE 6)
  check_reference kc-qa test-the-change ux $(ids §UX 13)
  check_skill kc-reviewer code-review $(ids §G 4) §G5 §G6 §G7 §G8
  check_skill kc-process self-correct $(ids §SC 5) §SC6 §SC7
  check_skill kc-process ready-for-human-review §H5 §H7 §H9 §H10 §H11 §H12 §H13
  check_skill kc-reviewer post-review $(ids §PC 12)
}

# do-a-task, the parent of assess and reproduce-the-issue, says reproduction runs inside assess and names the skill.
do_a_task=$plugins_root/kc-process/skills/do-a-task/SKILL.md
grep -q 'kc-engineer:reproduce-the-issue' "$do_a_task" || fail "do-a-task: does not name kc-engineer:reproduce-the-issue"
grep -qE '§DT1 .*§RP1' "$do_a_task" || fail "do-a-task: §DT1 does not cite §RP1"

verification="$plugins_root/kc-reviewer/skills/code-review/references/verification-detail.md"
for id in $(ids §V 13) §V14 §V15 §V16; do
  grep -qE "^- \[ \] $id " "$verification" || fail "verification record: box $id is missing"
done
grep -q 'verify-topic-receipts.sh' "$verification" || fail "verification record: does not name the receipts script it relies on"

[ "$failures" -eq 0 ] && echo "ok   process and review skills are steps and a checklist"
exit "$failures"

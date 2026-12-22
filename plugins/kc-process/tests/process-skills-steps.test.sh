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
  check_skill kc-process delegate $(ids §D 2)
  check_skill kc-qa test-the-change $(ids §QA 6)
  check_reference kc-qa test-the-change ui $(ids §UI 27 | sed -E 's/[^ ]*UI20( |$)//')
  check_reference kc-qa test-the-change e2e $(ids §EE 6)
  check_reference kc-qa test-the-change ux $(ids §UX 13)
  check_skill kc-reviewer code-review $(ids §G 4) §G5 §G6 §G7 §G8
  check_skill kc-process self-correct $(ids §SC 5) §SC6
  check_skill kc-process ready-for-human-review §H5 §H7 §H9 §H10 §H11 §H12 §H13
  # shellcheck disable=SC2016 # the backticks are the text looked for
  grep -qF 'record a walkthrough video (`kc-qa:record-video`)' "$plugins_root/kc-process/skills/ready-for-human-review/SKILL.md" ||
    fail "ready-for-human-review: the video step does not name the skill that records"
  check_skill kc-reviewer comment-on-pr $(ids §PC 9) §PC11 §PC13
}

# do-a-task, the parent of assess and reproduce-the-issue, says reproduction runs inside assess and names the skill.
do_a_task=$plugins_root/kc-process/skills/do-a-task/SKILL.md
grep -q 'kc-engineer:reproduce-the-issue' "$do_a_task" || fail "do-a-task: does not name kc-engineer:reproduce-the-issue"
grep -qE '§DT1 .*§RP1' "$do_a_task" || fail "do-a-task: §DT1 does not cite §RP1"
grep -q "calls \`kc-reviewer:code-review\` for the review" "$do_a_task" || fail "kc-process:do-a-task: the review of your own change calls the review skill"
grep -q "review someone else's change: \`kc-reviewer:code-review\`" "$do_a_task" || fail "kc-process:do-a-task: a review task goes to the review skill"
grep -q 'task-claims.sh' "$do_a_task" || fail "kc-process:do-a-task: overlap check missing"
grep -q 'files made only to hand on' "$do_a_task" || fail "kc-process:do-a-task: handed-on files cleanup box missing"
grep -q 'removed once the copy that matters is confirmed; files the person asked for stay' "$do_a_task" || fail "kc-process:do-a-task: handed-on files go, the person's own stay"
grep -q 're-read and the skill each names loaded' "$do_a_task" || fail "kc-process:do-a-task: hand-off re-read box missing"

# assess, its long wording included, still holds its steps.
assess=("$plugins_root"/kc-engineer/skills/assess/{SKILL,references/detail}.md)
grep -qh 'list how the codebase already does the same job' "${assess[@]}" || fail "kc-engineer:assess: existing-code step missing"
grep -qh 'Answer what you can before asking' "${assess[@]}" || fail "kc-engineer:assess: answer-first step missing"
grep -qh 'Keep what people have long relied on' "${assess[@]}" || fail "kc-engineer:assess: long-held behaviour step missing"
grep -qh 'Scope not widened' "${assess[@]}" || fail "kc-engineer:assess: adjacent problems must be offered as a follow-up"
grep -qh 'is a bug, never a question: reproduce it and fix it' "${assess[@]}" || fail "kc-engineer:assess: a differing result is a bug, not a question"
grep -qh 'gets its answer and no edit' "${assess[@]}" || fail "kc-engineer:assess: a question gets no edit in the same turn"

# The one post that needs no yes is the one guard-github-post.sh lets through, in the steps and in the long wording.
# shellcheck disable=SC2016 # backticks are markdown, not shell
for file in "$plugins_root"/kc-reviewer/skills/comment-on-pr/{SKILL,references/detail}.md; do
  grep -q 'a `gh pr comment` or a thread reply on your own PR' "$file" || fail "comment-on-pr ${file##*/}: does not say which posts need no yes"
done
# shellcheck disable=SC2016 # backticks are markdown, not shell
grep -q 'every `would remove:` line is a file that will be deleted' "$plugins_root/kc-process/skills/init/SKILL.md" || fail "init: does not name the files the installer would delete"

detail="$plugins_root/kc-reviewer/skills/code-review/references/detail.md"
for id in §V10 §V11; do
  grep -qE "^- \[ \] $id " "$detail" || fail "code-review detail: box $id is missing"
done

[ "$failures" -eq 0 ] && echo "ok   process and review skills are steps and a checklist"
exit "$failures"

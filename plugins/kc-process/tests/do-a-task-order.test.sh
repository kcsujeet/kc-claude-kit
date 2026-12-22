#!/usr/bin/env bash
# Checks that kc-process:do-a-task states the order of work (plan, build, review, queue, ship, later comments, merge) in numbered steps, that its boxes carry the same
# order (§DT4, §DT5, §DT7, §DT11), and that the look-back box naming the hand-off checklist's grader
# uses the current skill name (§LB6). Every other skill stays silent on the order:
# scripts/check-single-order.sh holds that.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugins_root=$(cd "$tests_dir/../.." && pwd)
skill="$plugins_root/kc-process/skills/do-a-task/SKILL.md"
look_back="$plugins_root/kc-process/skills/look-back/references/detail.md"

failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# The step numbers of the order list, by the skill each names.
step_of() { grep -nE "^[0-9]+\. .*$1" "$skill" | head -n 1 | cut -d: -f1; }
build=$(step_of '\*\*Build\*\*')
self_correct=$(step_of 'kc-process:self-correct')
queue=$(step_of '\*\*Queue:\*\*')
human_review=$(step_of 'kc-process:ready-for-human-review')
merge=$(step_of '\*\*Merge\*\*')
for step in "$build" "$self_correct" "$queue" "$human_review" "$merge"; do
  [ -n "$step" ] || fail "an order step is missing from kc-process:do-a-task"
done
if [ -n "$build" ] && [ -n "$self_correct" ] && [ -n "$queue" ] && [ -n "$human_review" ] && [ -n "$merge" ]; then
  [ "$build" -lt "$self_correct" ] && [ "$self_correct" -lt "$queue" ] && [ "$queue" -lt "$human_review" ] && [ "$human_review" -lt "$merge" ] || fail "the order must be build, review, queue, ship, merge"
fi
grep -qE '^5\. .*review and QA clean and the queue empty, with no question.*ship\.sh' "$skill" || fail "§DT4 shipping asks nothing once review, QA and the queue are clear"
grep -qE '^- \[ \] §DT4 Committed and shipped only with a clean review, a clean QA and an empty queue' "$skill" || fail "§DT4 must name what shipping needs"
grep -qE '^7\. \*\*Merge\*\* on the person' "$skill" || fail "the merge waits for the person's yes"
grep -qE '^- \[ \] §DT5 Self-correct ran once on the finished change' "$skill" || fail "§DT5 must be about self-correct"
grep -qE '^- \[ \] §DT7 The pull request was opened .* from the body file the hand-off wrote' "$skill" || fail "§DT7 must open the PR from the hand-off's body file"
grep -qE '^- \[ \] §DT11 Ready for human review confirmed the self-correct record matches the committed content' "$skill" || fail "§DT11 must carry the record match"
grep -q 'This skill is the only place that states the order of work' "$skill" || fail "kc-process:do-a-task must say it owns the order"
grep -qE '^- \[ \] §LB6 .*graded by kc-process:ready-for-human-review' "$look_back" || fail "§LB6 must name kc-process:ready-for-human-review as the checklist's grader"

# A step number breaks at the next reorder: text names the skill that holds the rule.
numbered=$(grep -rnE "do-a-task[^)]{0,10}step [0-9]|step [0-9]'s bar" "$plugins_root"/*/scripts "$plugins_root"/*/skills "$plugins_root"/*/hooks "$plugins_root/../CLAUDE.md" || true)
[ -z "$numbered" ] || fail "no script, skill or hook text names a do-a-task step number: $(cut -c1-80 <<< "$numbered" | sed "s|$plugins_root/||")"

[ "$failures" -eq 0 ] && echo "ok   kc-process:do-a-task states the order of work"
exit "$failures"

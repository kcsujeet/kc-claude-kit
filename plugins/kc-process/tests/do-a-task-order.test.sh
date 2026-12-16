#!/usr/bin/env bash
# Checks that kc-process:do-a-task states the order of work (build, self-correct, the person looks, commit,
# ready for human review, push, look back, clean up) in numbered steps, that its boxes carry the same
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
build=$(step_of '\*\*Build:\*\*')
self_correct=$(step_of 'kc-process:self-correct')
human_review=$(step_of 'kc-process:ready-for-human-review')
push=$(step_of '\*\*Push and open the pull request\*\*')
for step in "$build" "$self_correct" "$human_review" "$push"; do
  [ -n "$step" ] || fail "an order step is missing from kc-process:do-a-task"
done
if [ -n "$build" ] && [ -n "$self_correct" ] && [ -n "$human_review" ] && [ -n "$push" ]; then
  [ "$build" -lt "$self_correct" ] && [ "$self_correct" -lt "$human_review" ] && [ "$human_review" -lt "$push" ] || fail "the order must be build, self-correct, ready for human review, push"
fi
grep -qE '^4\. \*\*Self-correct\*\*.*the person looks.*commit locally' "$skill" || fail "step 4 must hold self-correct, the person looking, then the commit"
grep -qE '^- \[ \] §DT4 Committed locally only after the person looked at the self-corrected change' "$skill" || fail "§DT4 must put the commit after the person looked"
grep -qE '^4\. .*go-ahead\.sh" show.*only then the person looks' "$skill" || fail "§DT15 everything that could stop the commit is checked before the person looks"
grep -qE '^5\. .*record the video now, on the final version' "$skill" || fail "§DT16 the video is recorded after the yes, on the final version"
grep -qE '^6\. .*merging keeps its own approval' "$skill" || fail "§DT16 the yes never covers a merge"
grep -qE '^- \[ \] §DT5 Self-correct ran once on the finished change' "$skill" || fail "§DT5 must be about self-correct"
grep -qE '^- \[ \] §DT7 The pull request was opened .* from the body file the hand-off wrote' "$skill" || fail "§DT7 must open the PR from the hand-off's body file"
grep -qE '^- \[ \] §DT11 Ready for human review confirmed the self-correct record matches the committed content' "$skill" || fail "§DT11 must carry the record match"
grep -q 'This skill is the only place that states the order of work' "$skill" || fail "kc-process:do-a-task must say it owns the order"
grep -qE '^- \[ \] §LB6 .*graded by kc-process:ready-for-human-review' "$look_back" || fail "§LB6 must name kc-process:ready-for-human-review as the checklist's grader"

[ "$failures" -eq 0 ] && echo "ok   kc-process:do-a-task states the order of work"
exit "$failures"

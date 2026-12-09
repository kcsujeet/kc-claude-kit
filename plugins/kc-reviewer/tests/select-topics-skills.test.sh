#!/usr/bin/env bash
# Every topic select-topics.sh can dispatch has a handbook skill with at least one checklist box, so a
# reviewer always has boxes to grade and verify-topic-blocks.sh always has boxes to check. project-conventions
# grades the repo's own .claude/review-conventions.md, so it is not looked up in the handbook.
# Usage: select-topics-skills.test.sh [<select-topics script> <handbook skills dir>] (defaults: this kit's).
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
select_topics=${1:-$(dirname "$tests_dir")/scripts/select-topics.sh}
skills_dir=${2:-$(dirname "$(dirname "$tests_dir")")/kc-handbook/skills}

failures=0
checked=0
topics=$(grep -oE '(run_topic|skip_topic|run_always_topic) [a-z][a-z-]*' "$select_topics" | awk '{ print $2 }' | sort -u)
for topic in $topics; do
  [ "$topic" != project-conventions ] || continue
  # `run_topic "$1"` inside a helper is not a topic name.
  [ "${#topic}" -gt 1 ] || continue
  checked=$((checked + 1))
  skill=$skills_dir/$topic/SKILL.md
  if [ ! -f "$skill" ]; then
    echo "FAIL select-topics.sh can dispatch $topic, but there is no $topic skill at $skill"
    failures=$((failures + 1))
  elif ! grep -Eq '^- \[ \] §[A-Za-z]+[0-9]+' "$skill"; then
    echo "FAIL select-topics.sh can dispatch $topic, but $skill has no checklist box (- [ ] §X1 ...)"
    failures=$((failures + 1))
  fi
done
[ "$checked" -gt 0 ] || { echo "FAIL no topics read from $select_topics"; exit 1; }
[ "$failures" -eq 0 ] && echo "ok   $checked dispatchable topics each have a skill with checklist boxes"
exit "$failures"

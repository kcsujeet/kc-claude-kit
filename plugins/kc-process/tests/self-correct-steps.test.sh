#!/usr/bin/env bash
# Checks that kc-process:self-correct keeps the fix-writing habits that no script can run for it, each in its
# step and on its checklist box (dead code is run against every input state before it is removed,
# a duplication finding is fixed by one shared copy, QA findings are fixed after the record), and
# that kc-process:ready-for-human-review keeps the every-comment-answered check, which ready-receipt.sh enforces.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
# The wording lives in references/detail.md; a skill and its detail are read as one text.
self_correct=$(mktemp)
human_review=$(mktemp)
trap 'rm -f "$self_correct" "$human_review"' EXIT
cat "$plugin_dir/skills/self-correct/SKILL.md" "$plugin_dir/skills/self-correct/references/detail.md" > "$self_correct"
cat "$plugin_dir/skills/ready-for-human-review/SKILL.md" "$plugin_dir/skills/ready-for-human-review/references/detail.md" > "$human_review"

failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

grep -q 'Prove dead code dead (every input state: null, undefined, empty, zero)' "$self_correct" || fail "dead-code removal must run every input state"
grep -q 'Fix a duplication finding by consolidating to one copy' "$self_correct" || fail "duplication step missing"
grep -q 'A QA finding is fixed, added to .fixes.txt., and the record written again' "$self_correct" || fail "§SC5 QA findings are fixed after the record"
grep -qE '^- \[ \] §SC4 .*every input state its type admits \(null, undefined, empty\).*consolidating to one copy' "$self_correct" || fail "§SC4 must carry dead-code and duplication checks"
# shellcheck disable=SC2016 # the backticks are in the text under test
grep -q 'or `not so: <what you read>`, never the plan' "$self_correct" || fail "the detail must say the plan is no reason to drop a finding"
# shellcheck disable=SC2016  # backticks are literal Markdown
grep -qE '^- \[ \] §SC3 .*dropped with its reason, moved to named work' "$self_correct" || fail "§SC3 must name each way to settle a finding"
grep -qE '^- \[ \] §SC1 One review of the whole change' "$self_correct" || fail "§SC1 must hold one review"
grep -qE '^- \[ \] §SC2 One writer' "$self_correct" || fail "§SC2 must name the one writer"
grep -qE '^- \[ \] §SC5 The record names the content reviewed \(its tree hash\), not a commit' "$self_correct" || fail "§SC5 must key the record on the tree hash"
grep -qE '^- \[ \] §H11 A .kc-process:self-correct. record matches the content handed over' "$human_review" || fail "§H11 must carry the record match"
grep -q 'ready-receipt.sh. refuses while one has no reply from the author' "$human_review" || fail "the receipt refuses while a PR comment is unanswered"
grep -qE '^- \[ \] §H5 .*every PR comment, bot reviewers included, has a reply' "$human_review" || fail "§H5 must carry the every-comment-answered check"
grep -q 'Comments, QA and feedback get no new review' "$self_correct" || fail "later changes get no new review"
grep -q 'Read every waiting comment first' "$self_correct" || fail "a later change collects every comment before it fixes"
grep -q 'the full suite once, at the end, through .run-once.sh.' "$self_correct" || fail "the full tests run once, at the end"
grep -q 'next-review.sh. --pass\|next-review.sh" --pass' "$self_correct" || fail "the exceptions are decided by next-review.sh"
grep -q '^## Feedback during an open review' "$self_correct" || fail "the skill says what to do with feedback during an open review"
grep -q 'note feedback and build nothing' "$self_correct" || fail "feedback during an open review is noted, not built"

[ "$failures" -eq 0 ] && echo "ok   self-correct and ready-for-human-review steps"
exit "$failures"

#!/usr/bin/env bash
# Checks that kc-process:self-correct keeps the fix-writing habits that no script can run for it, each in its
# step and on its checklist box (dead code is run against every input state before it is removed,
# a duplication finding is fixed by one shared copy, QA walk findings are fixed after the record), and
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

grep -q 'Code a topic calls dead is proven dead before it goes' "$self_correct" || fail "dead-code removal bullet missing"
grep -q 'every input state its type admits (null, undefined, empty, zero)' "$self_correct" || fail "dead-code removal must run every input state"
grep -q 'A duplication finding is fixed by consolidating to one copy' "$self_correct" || fail "duplication bullet missing"
# shellcheck disable=SC2016  # backticks are literal Markdown
grep -q 'A walk finding is fixed and settled in `final.txt`' "$self_correct" || fail "§SC5 QA walk findings are fixed after the record"
grep -qE '^- \[ \] §SC4 .*every input state its type admits \(null, undefined, empty\).*consolidating to one copy' "$self_correct" || fail "§SC4 must carry dead-code and duplication checks"
# shellcheck disable=SC2016 # the backticks are in the text under test
grep -q 'or `not so: <what you read>`, never the plan)' "$self_correct" || fail "step 10 must say the plan is no reason to drop a finding"
# shellcheck disable=SC2016  # backticks are literal Markdown
grep -qE '^- \[ \] §SC3 .*dropped with its reason, moved to named work' "$self_correct" || fail "§SC3 must name each way to settle a finding"
grep -qE '^- \[ \] §SC1 Rounds converge.*at most 2' "$self_correct" || fail "§SC1 must hold the rounds to at most 2"
grep -qE '^- \[ \] §SC2 One writer' "$self_correct" || fail "§SC2 must name the one writer"
grep -qE '^- \[ \] §SC5 The record names the content reviewed \(its tree hash\), not a commit' "$self_correct" || fail "§SC5 must key the record on the tree hash"
grep -qE '^- \[ \] §H11 A .kc-process:self-correct. record matches the content handed over' "$human_review" || fail "§H11 must carry the record match"
grep -q 'ready-receipt.sh. refuses while one has no reply from the author' "$human_review" || fail "the receipt refuses while a PR comment is unanswered"
grep -qE '^- \[ \] §H5 .*every PR comment, bot reviewers included, has a reply' "$human_review" || fail "§H5 must carry the every-comment-answered check"
# shellcheck disable=SC2016  # backticks are literal Markdown
grep -qE '^- \[ \] §SC9 A later push .*one round on what is new .*a walk of only the screens it changed.*`fixed` line naming a failing-first test' "$self_correct" || fail "§SC9 must hold a later push to one round on what is new, a walk of the screens it changed, its own uses check and a failing-first test"
# shellcheck disable=SC2016  # backticks are literal Markdown
grep -q 'Run the full tests once, at the end, through .*run-once.sh' "$self_correct" || fail "a later push runs the full tests once, at the end"
grep -q 'Read every waiting comment first, then fix, review and push them together' "$self_correct" || fail "a later push collects every comment before it fixes"
# shellcheck disable=SC2016  # backticks are literal Markdown
grep -q 'write --rounds 1` accepts content changed after round 1' "$self_correct" || fail "a later push step must say --rounds 1 settles in final.txt on its own"
grep -q 'The first push of a branch gets up to two rounds and the QA walk' "$self_correct" || fail "the first push keeps two rounds and the QA walk"
# shellcheck disable=SC2016  # backticks are literal Markdown
grep -q '^## Feedback during an open round' "$self_correct" || fail "tweak 2 the skill says what to do with feedback that arrives during an open round"
grep -q 'is noted, not built' "$self_correct" || fail "tweak 2 feedback during an open round is noted, not built"
grep -q 'checked once, in the next round the plan allows' "$self_correct" || fail "tweak 2 noted feedback is checked once in the next round the plan allows"
grep -q 'With no round left, check it yourself' "$self_correct" || fail "tweak 2 with no round left the agent checks it itself"

[ "$failures" -eq 0 ] && echo "ok   self-correct and ready-for-human-review steps"
exit "$failures"

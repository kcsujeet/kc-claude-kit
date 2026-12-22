#!/usr/bin/env bash
# Checks the text that makes a public path get tested: kc-reviewer:code-review's hard rule, its report's QA line
# and the §V10 and §V11 boxes. select-topics.test.sh checks the QA= line these depend on.
# shellcheck disable=SC2016 # the patterns hold literal backticks from the Markdown they check
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
# A skill and its detail are read as one text.
review_dir="$plugin_dir/skills/code-review"
review_text=$(mktemp)
trap 'rm -f "$review_text"' EXIT
cat "$review_dir/SKILL.md" "$review_dir/references/detail.md" > "$review_text"
review="$review_text"
verification="$review_dir/references/detail.md"
review_skill="$review_dir/SKILL.md"

max_skill_lines=500
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

grep -q 'When `select-topics.sh` prints `QA=required`' "$review" || fail "kc-reviewer:code-review: hard rule on QA=required"
grep -q 'the reviewer has seen each changed behaviour themselves' "$review" || fail "kc-reviewer:code-review: every changed behaviour is tested by the reviewer"
grep -q 'skipped a change made for someone else' "$review" || fail "kc-reviewer:code-review: a re-review tests the delta, not only its own findings"
grep -q 'gives the public-path reason (`qa: public or guest path`), a signed-out visitor can reach the change, and only then the review also runs it as every audience' "$review" || fail "kc-reviewer:code-review: only the public-path reason tests every audience"
grep -q 'with the public-path reason, also signed out and each replayed write' "$review" || fail "kc-reviewer:code-review: the Test line asks for audiences only with the public-path reason"
grep -qE '^- \[ \] §V11 .*qa-item.*receipt' "$verification" || fail "§V11 box: a qa-item needs a receipt"
grep -q 'signed out in a fresh browser profile included' "$review" || fail "kc-reviewer:code-review: the test includes signed out"
! grep -q 'kc-qa:' "$review" || fail "kc-reviewer:code-review: a role never names another role's skill, so the test names no kc-qa skill"
grep -q 'kc-qa:test-the-change' "$plugin_dir/../kc-process/skills/self-correct/SKILL.md" || fail "kc-process:self-correct: the test names kc-qa:test-the-change"
grep -qF '**QA:** <'  "$review" || fail "kc-reviewer:code-review: the report template has a QA line"
grep -qE '^- \[ \] §V10 .*public-path reason.*QA.*both replays' "$verification" || fail "§V10 box: a public-path reason names each audience and replay"
grep -q 'N/A: no public-path reason)' "$verification" || fail "verification-topic §V10 box: its N/A condition"
[ "$(wc -l < "$review_skill")" -lt "$max_skill_lines" ] || fail "kc-reviewer:code-review SKILL.md must stay under $max_skill_lines lines"
grep -q 'replayed with another record' "$plugin_dir/../kc-qa/skills/test-the-change/references/e2e.md" || fail "kc-qa:test-the-change: the e2e replay box"
! grep -q 'it is not a security review' "$review" || fail "kc-reviewer:code-review: 'What this skill is not' must not deny the security topic it runs"

[ "$failures" -eq 0 ] && echo "ok   security QA text"
exit "$failures"

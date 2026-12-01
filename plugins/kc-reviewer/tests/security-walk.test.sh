#!/usr/bin/env bash
# Checks the text that makes a public path get walked: kc-reviewer:code-review's hard rule and walk receipt,
# the security row in its topic table and status template, the security topic's contract, and the
# verification record's §V10 box. select-topics.test.sh checks the WALK= line these depend on.
# shellcheck disable=SC2016 # the patterns hold literal backticks from the Markdown they check
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
# Wording moved to references/detail.md (the review skill) and verification-detail.md (the topic) is
# checked where it now lives: each pair is read as one text.
review_dir="$plugin_dir/skills/code-review"
review_text=$(mktemp)
verification_text=$(mktemp)
trap 'rm -f "$review_text" "$verification_text"' EXIT
cat "$review_dir/SKILL.md" "$review_dir/references/detail.md" > "$review_text"
cat "$review_dir/references/verification-detail.md" > "$verification_text"
review="$review_text"
verification="$verification_text"
review_skill="$review_dir/SKILL.md"
reviewer="$plugin_dir/agents/reviewer.md"

max_skill_lines=500
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

grep -q 'When `select-topics.sh` prints `WALK=required`' "$review" || fail "kc-reviewer:code-review: hard rule on WALK=required"
grep -q 'the reviewer has seen each changed behaviour themselves' "$review" || fail "kc-reviewer:code-review: every changed behaviour is walked by the reviewer"
grep -q 'skipped a change made for someone else' "$review" || fail "kc-reviewer:code-review: a re-review walks the delta, not only its own findings"
grep -q 'gives the public-path reason (`walk: public or guest path`), a signed-out visitor can reach the change, and only then the review also runs it as every audience' "$review" || fail "kc-reviewer:code-review: only the public-path reason walks every audience"
grep -q 'with the public-path reason, also the audiences walked (signed out included)' "$review" || fail "kc-reviewer:code-review: the Walk line asks for audiences only with the public-path reason"
grep -qE '^- \[ \] §V11 .*walk-item.*Walk:.*no receipt FAILS' "$verification" || fail "verification-topic §V11 box: a walk-item with no receipt FAILS"
grep -q 'signed out in a fresh browser profile included' "$review" || fail "kc-reviewer:code-review: the walk includes signed out"
! grep -q 'kc-qa:' "$review" || fail "kc-reviewer:code-review: a role never names another role's skill, so the walk names no kc-qa skill"
grep -q 'kc-qa:ui' "$plugin_dir/../kc-process/skills/self-correct/SKILL.md" || fail "kc-process:self-correct: the walk names kc-qa:ui"
grep -q 'kc-qa:e2e' "$plugin_dir/../kc-process/skills/self-correct/SKILL.md" || fail "kc-process:self-correct: the walk names kc-qa:ui and kc-qa:e2e"
grep -q '^- Walk: ' "$review" || fail "kc-reviewer:code-review: the Checklist template has a Walk line"
grep -qE '^\| security \| a handler, route' "$review" || fail "kc-reviewer:code-review: security row in the topic table"
grep -qE '^\| security \| \.\.\. \|' "$review" || fail "kc-reviewer:code-review: security row in the topic-status template"
grep -qE '^- \[ \] §V10 .*public-path walk reason.*Walk:.*no receipt FAILS' "$verification" || fail "verification-topic §V10 box: a public-path reason with no receipt FAILS"
grep -q 'N/A: no public-path reason)' "$verification" || fail "verification-topic §V10 box: its N/A condition"
grep -q 'other walk-items are §V11' "$verification" || fail "verification-topic §V10: every other walk-item is §V11's"
grep -q 'grepped request surface: N hits' "$verification" || fail "verification-topic §V2: the security receipt"
grep -qE '^\| security \| no handler, route, callback or request input' "$reviewer" || fail "the reviewer's N/A table has the security row"
[ "$(wc -l < "$review_skill")" -lt "$max_skill_lines" ] || fail "kc-reviewer:code-review SKILL.md must stay under $max_skill_lines lines"
grep -q 'replayed with another record' "$plugin_dir/../kc-qa/skills/e2e/SKILL.md" || fail "kc-qa:e2e: the replay box"
! grep -q 'it is not a security review' "$review" || fail "kc-reviewer:code-review: 'What this skill is not' must not deny the security topic it runs"
grep -q 'correctness, security, project-conventions) was walked' "$verification" || fail "verification self-review: the topic list includes security"

[ "$failures" -eq 0 ] && echo "ok   security walk text"
exit "$failures"

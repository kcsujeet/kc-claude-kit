#!/usr/bin/env bash
# Tests what the person is asked to type: every approval phrase a guard waits for is a few plain words, so nobody
# has to learn a command, a setting or a code word to say yes.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
plugins_dir=$(cd "$tests_dir/../.." && pwd)
readonly PLAIN_PHRASE='^[A-Za-z]+( [A-Za-z]+){1,4}$'
readonly CODE_WORDS='(^| )(prose|hook|guard|token|ledger|lint|diff|repo|tree|receipt|env|sha)( |$)'

is_plain() { grep -Eq "$PLAIN_PHRASE" <<< "$1" && ! grep -Eiq "$CODE_WORDS" <<< "$1"; }
expect_plain() { if is_plain "$2"; then record "$1" ok; else record "$1" fail "not plain words: $2"; fi; }
expect_not_plain() { if is_plain "$2"; then record "$1" fail "passed: $2"; else record "$1" ok; fi; }

# Fewer than the kit had when this was written means the sweep stopped matching, not that phrases went away.
readonly MIN_PHRASES=5
phrase_count=0
while IFS= read -r line; do
  phrase_count=$((phrase_count + 1))
  expect_plain "${line%%:*}: the phrase is plain words" "$(sed -E "s/^[^']*'([^']*)'.*$/\1/" <<< "$line")"
done < <(cd "$plugins_dir" && grep -rE "^(readonly )?[A-Z_]*PHRASE='" --include='*.sh' . | grep -v '/tests/')
expect_eq "the sweep finds the phrases" yes "$([ "$phrase_count" -ge "$MIN_PHRASES" ] && echo yes || echo no)"

expect_not_plain "a setting is not plain words" "SHOP_MERGE=1"
expect_not_plain "a command is not plain words" "run ship.sh --now"
expect_not_plain "a code word is not plain words" "approve prose"
expect_plain "an everyday yes is" "approve merge"

finish

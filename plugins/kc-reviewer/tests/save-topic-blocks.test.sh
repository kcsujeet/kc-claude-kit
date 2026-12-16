#!/usr/bin/env bash
# Tests scripts/save-topic-blocks.sh (code-review §G11): a saved block is what the reviewer returned, word for word.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
require_jq
save="$(dirname "$tests_dir")/scripts/save-topic-blocks.sh"
round="$work_dir/round-1"
mkdir -p "$round"
export CLAUDE_CONFIG_DIR="$work_dir/config"
agents="$CLAUDE_CONFIG_DIR/projects/shop/session/subagents"
mkdir -p "$agents"
last_status=0
run_save() { last_status=0; last_output=$(bash "$save" "$round" "$@" 2>&1) || last_status=$?; }

naming_block=$'TOPIC: naming\nREVIEWER: naming-1\nSTATUS: FAIL\nPASSED: §N1, §N3\nBOXES:\n- [FAIL] §N6: src/cart.ts:4 `total` & "quotes" \\ kept, 10% off\nFINDINGS:\n- 🟡 src/cart.ts:4: start it with a verb.'
{ assistant_entry "reading the diff"; assistant_entry "$naming_block"; } > "$agents/agent-a1.jsonl"
run_save a1
expect_eq "§G11 an agent id is found and saved" 0 "$last_status"
expect_eq "§G11 the saved block is what the reviewer returned, word for word" "$naming_block" "$(cat "$round/verdicts/naming.txt")"

{ assistant_entry "$naming_block"; assistant_entry $'TOPIC: naming\nSTATUS: PASS\nPASSED: §N1\nFINDINGS:\n- none'; assistant_entry "that is my block"; } > "$agents/agent-a1.jsonl"
run_save "$agents/agent-a1.jsonl"
expect_eq "a regraded block replaces the first one, and gets the reviewer's id" $'TOPIC: naming\nREVIEWER: a1\nSTATUS: PASS\nPASSED: §N1\nFINDINGS:\n- none' "$(cat "$round/verdicts/naming.txt")"

printf '%s\n' 'Here are both blocks:' '```' 'TOPIC: clarity' 'STATUS: PASS' 'PASSED: §C1' '' 'TOPIC: structure' 'STATUS: PASS' 'PASSED: §S1' '```' > "$work_dir/plain.txt"
run_save "$work_dir/plain.txt"
expect_eq "a plain text file with two blocks saves two files" "PASSED: §C1 PASSED: §S1" "$(grep -h PASSED "$round/verdicts/clarity.txt" "$round/verdicts/structure.txt" | paste -sd ' ' -)"
expect_eq "and nothing but the block, the fence around it left out" $'TOPIC: structure\nREVIEWER: plain\nSTATUS: PASS\nPASSED: §S1' "$(cat "$round/verdicts/structure.txt")"
assistant_entry $'I read every file. Here is my block:\n\nTOPIC: react\nSTATUS: PASS\nPASSED: §R1' > "$agents/agent-a4.jsonl"
run_save a4
expect_eq "a sentence before the block does not hide it" $'TOPIC: react\nREVIEWER: a4\nSTATUS: PASS\nPASSED: §R1' "$(cat "$round/verdicts/react.txt" 2>/dev/null)"
expect_not_contains "text around the blocks is left out" "Here are both" "$(cat "$round/verdicts/clarity.txt")"

assistant_entry $'SKEPTIC:\nJOB: adds a sale badge\nFINDINGS:\n- none' > "$agents/agent-s1.jsonl"
run_save s1
expect_contains "the skeptic's block goes to skeptic.txt" "JOB: adds a sale badge" "$(cat "$round/skeptic.txt")"

assistant_entry "I could not read the diff" > "$agents/agent-b2.jsonl"
assistant_entry $'TOPIC: testing\nSTATUS: PASS\nPASSED: §T1' > "$agents/agent-b3.jsonl"
run_save b2 b3 nobody
expect_eq "a reviewer with no block fails the save" 1 "$last_status"
expect_contains "it names that reviewer" "b2 returned no TOPIC: or SKEPTIC: block" "$last_output"
expect_contains "it names an id with no transcript" "no file or agent transcript for nobody" "$last_output"
expect_eq "the others are still saved" yes "$([ -f "$round/verdicts/testing.txt" ] && echo yes || echo no)"
run_save
expect_eq "no reviewer named is a usage error" 2 "$last_status"

finish

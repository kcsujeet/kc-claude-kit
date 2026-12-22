#!/usr/bin/env bash
# Tests scripts/save-review-reports.sh (code-review §G11): a saved report is what the reviewer returned, word for word.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
require_jq
save="$(dirname "$tests_dir")/scripts/save-review-reports.sh"
round="$work_dir/round-1"
mkdir -p "$round"
export CLAUDE_CONFIG_DIR="$work_dir/config"
agents="$CLAUDE_CONFIG_DIR/projects/shop/session/subagents"
mkdir -p "$agents"
last_status=0
run_save() { last_status=0; last_output=$(bash "$save" "$round" "$@" 2>&1) || last_status=$?; }

report=$'REVIEW: bugs-1\nFINDINGS:\n- 🔴 src/cart.ts:4 (correctness): `total` & "quotes" \\ kept, 10% off. Fix.'
{ assistant_entry "reading the diff"; assistant_entry "$report"; } > "$agents/agent-a1.jsonl"
run_save a1
expect_eq "§G11 an agent id is found and saved" 0 "$last_status"
expect_eq "§G11 the saved report is what the reviewer returned, word for word" "$report" "$(cat "$round/verdicts/bugs-1.txt")"

{ assistant_entry "$report"; assistant_entry $'REVIEW: bugs-1\nFINDINGS:\n- none'; assistant_entry "that is my report"; } > "$agents/agent-a1.jsonl"
run_save "$agents/agent-a1.jsonl"
expect_eq "a later report replaces the first one" $'REVIEW: bugs-1\nFINDINGS:\n- none' "$(cat "$round/verdicts/bugs-1.txt")"

printf '%s\n' 'Here are both:' '```' 'REVIEW: bugs-2' 'FINDINGS:' '- none' '' 'REVIEW: rules' 'FINDINGS:' '- none' '```' > "$work_dir/plain.txt"
run_save "$work_dir/plain.txt"
expect_eq "a plain text file with two reports saves two files, the fence left out" $'REVIEW: bugs-2\nFINDINGS:\n- none|REVIEW: rules\nFINDINGS:\n- none' "$(cat "$round/verdicts/bugs-2.txt")|$(cat "$round/verdicts/rules.txt")"

assistant_entry $'I read every file.\n\nREVIEW: skeptic\nFINDINGS:\n- none' > "$agents/agent-s1.jsonl"
run_save s1
expect_eq "the skeptic's report goes to skeptic.txt, the sentence before it left out" $'REVIEW: skeptic\nFINDINGS:\n- none' "$(cat "$round/skeptic.txt")"

assistant_entry "I could not read the diff" > "$agents/agent-b2.jsonl"
rm "$round/verdicts/rules.txt"
assistant_entry $'REVIEW: rules\nFINDINGS:\n- none' > "$agents/agent-b3.jsonl"
run_save b2 b3 nobody
expect_eq "a reviewer with no report fails the save" 1 "$last_status"
expect_contains "it names that reviewer" "b2 returned no REVIEW: report" "$last_output"
expect_contains "it names an id with no transcript" "no file or agent transcript for nobody" "$last_output"
expect_eq "the others are still saved" yes "$([ -f "$round/verdicts/rules.txt" ] && echo yes || echo no)"
run_save
expect_eq "no reviewer named is a usage error" 2 "$last_status"

finish

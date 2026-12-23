#!/usr/bin/env bash
# Tests skills/write-for-humans/scripts/check-writing.sh: each rule it holds fails on a text that breaks only
# that rule, and a set of texts shares no opening or closing words.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
check=$plugin_dir/skills/write-for-humans/scripts/check-writing.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ "$#" -eq 0 ] || printf '%s\n' "$@" | sed 's/^/     /'; failures=$((failures + 1)); }
expect_contains() { case "$3" in *"$2"*) pass "$1" ;; *) fail "$1" "missing: $2" "in: $3" ;; esac; }
# Runs the check; prints its output, or "clean" when it passes.
run_check() { local output status=0; output=$(bash "$check" "$@" 2>&1) || status=$?; if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi; }
write_text() { printf '%s\n' "$2" > "$work_dir/$1.txt"; echo "$work_dir/$1.txt"; }

expect_eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2" "actual:   $3"; fi; }

# --- each rule on its own ----------------------------------------------------------------------------
make_sentence() { seq 1 "$1" | sed 's/^/w/' | tr '\n' ' ' | sed 's/ $/./'; }
expect_contains "a sentence of 26 words fails" "has a 26-word sentence" "$(run_check "$(write_text long "$(make_sentence 26)")")"
expect_eq "a sentence of exactly 25 words passes" clean "$(run_check "$(write_text exact "$(make_sentence 25)")")"
expect_contains "a bullet of 26 words fails" "has a 26-word sentence" "$(run_check "$(write_text bullet "- $(make_sentence 26)")")"

three="The receipt is slow. The attachments load first. The page waits for them."
expect_contains "a paragraph of three sentences fails" "has a paragraph of 3 sentences" "$(run_check "$(write_text three "$three")")"
expect_eq "the same three sentences in two paragraphs pass" clean "$(run_check "$(write_text split "The receipt is slow. The attachments load first.

The page waits for them.")")"
expect_eq "--comments skips the paragraph rule" clean "$(run_check --comments "$(write_text comment "$three")")"
expect_eq "a list of one-sentence bullets passes" clean "$(run_check "$(write_text bullets "Changes:
- The receipt loads faster.
- The attachments load last.
- The page shows a count.")")"
expect_eq "sentences in a code block and in inline code are not counted" clean "$(run_check "$(write_text code "The fix is one line.

\`\`\`
First. Second. Third. Fourth.
\`\`\`
Run \`a. b. c. d.\` to see it.")")"
expect_eq "e.g. and i.e. do not end a sentence" clean "$(run_check "$(write_text abbreviations "Use a plain word (e.g. starts, i.e. not queued). It reads better.")")"

for word in "enqueued" "enqueue" "dequeues" "instantiates" "invoked" "invoking"; do
  expect_contains "the step word \"$word\" fails" "uses the step word" "$(run_check "$(write_text "step-$word" "The report is $word after the payment.")")"
done
expect_eq "plain words for the same step pass" clean "$(run_check "$(write_text plain "The report starts after the payment finishes.")")"

# --- a set of texts --------------------------------------------------------------------------------------
count_text=$(write_text one "Could we name this total? It reads like a count.")
archived_text=$(write_text two "The list hides archived items. This total counts them.")
helper_text=$(write_text three "Could we use the list helper here? It skips archived items.")
set_output=$(run_check "$count_text" "$archived_text" "$helper_text")
expect_contains "two texts that open with the same two words fail, naming the later one" "three.txt: opens the same way as $count_text" "$set_output"
off_by_one_text=$(write_text four "The total is off by one. Does it count archived items, like the list?")
empty_carts_text=$(write_text five "The count skips empty carts. Does it count archived items, like the list?")
expect_contains "two texts that end with the same two words fail, naming the later one" "five.txt: ends the same way as $off_by_one_text" "$(run_check "$off_by_one_text" "$empty_carts_text")"
name_text=$(write_text six "Name this total. It reads like a count.")
skip_text=$(write_text seven "The list hides archived items. Could this total skip them?")
expect_eq "texts that open and end differently pass" clean "$(run_check "$name_text" "$skip_text")"
first_reply=$(write_text eight "Fixed in abc123.")
second_reply=$(write_text nine "Fixed in def456.")
expect_eq "one-sentence replies are left out of the set check" clean "$(run_check "$first_reply" "$second_reply")"
expect_eq "one text alone has nothing to share an opener with" clean "$(run_check "$count_text")"

first_issue=$(write_text first-issue "**issue**
The total skips archived orders. Count them too.")
second_issue=$(write_text second-issue "**issue**
A late refund shows twice. Read it once.")
expect_eq "two comments may carry the same label" clean "$(run_check --comments "$first_issue" "$second_issue")"
same_start=$(write_text same-start "**question**
The total skips empty carts. Is that wanted?")
expect_contains "the words after the label are still compared" "opens the same way" "$(run_check --comments "$first_issue" "$same_start")"

# --- usage ---------------------------------------------------------------------------------------------
status=0; bash "$check" >/dev/null 2>&1 || status=$?
expect_eq "no argument is a usage error" 2 "$status"
status=0; bash "$check" "$work_dir/missing.txt" >/dev/null 2>&1 || status=$?
expect_eq "a missing file is a usage error" 2 "$status"

exit "$failures"

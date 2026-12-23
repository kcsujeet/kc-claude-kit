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
result() { local output status=0; output=$(bash "$check" "$@" 2>&1) || status=$?; if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi; }
text() { printf '%s\n' "$2" > "$work_dir/$1.txt"; echo "$work_dir/$1.txt"; }

expect_eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2" "actual:   $3"; fi; }

# --- each rule on its own ----------------------------------------------------------------------------
words() { seq 1 "$1" | sed 's/^/w/' | tr '\n' ' ' | sed 's/ $/./'; }
expect_contains "a sentence of 26 words fails" "has a 26-word sentence" "$(result "$(text long "$(words 26)")")"
expect_eq "a sentence of exactly 25 words passes" clean "$(result "$(text exact "$(words 25)")")"
expect_contains "a bullet of 26 words fails" "has a 26-word sentence" "$(result "$(text bullet "- $(words 26)")")"

three="The receipt is slow. The attachments load first. The page waits for them."
expect_contains "a paragraph of three sentences fails" "has a paragraph of 3 sentences" "$(result "$(text three "$three")")"
expect_eq "the same three sentences in two paragraphs pass" clean "$(result "$(text split "The receipt is slow. The attachments load first.

The page waits for them.")")"
expect_eq "--comments skips the paragraph rule" clean "$(result --comments "$(text comment "$three")")"
expect_eq "a list of one-sentence bullets passes" clean "$(result "$(text bullets "Changes:
- The receipt loads faster.
- The attachments load last.
- The page shows a count.")")"
expect_eq "sentences in a code block and in inline code are not counted" clean "$(result "$(text code "The fix is one line.

\`\`\`
First. Second. Third. Fourth.
\`\`\`
Run \`a. b. c. d.\` to see it.")")"
expect_eq "e.g. and i.e. do not end a sentence" clean "$(result "$(text abbreviations "Use a plain word (e.g. starts, i.e. not queued). It reads better.")")"

for word in "enqueued" "enqueue" "dequeues" "instantiates" "invoked" "invoking"; do
  expect_contains "the step word \"$word\" fails" "uses the step word" "$(result "$(text "step-$word" "The report is $word after the payment.")")"
done
expect_eq "plain words for the same step pass" clean "$(result "$(text plain "The report starts after the payment finishes.")")"

# --- a set (§WH7) --------------------------------------------------------------------------------------
a=$(text one "Could we name this total? It reads like a count.")
b=$(text two "The list hides archived items. This total counts them.")
c=$(text three "Could we use the list helper here? It skips archived items.")
set_output=$(result "$a" "$b" "$c")
expect_contains "two texts that open with the same two words fail, naming the later one" "three.txt: opens the same way as $a" "$set_output"
d=$(text four "The total is off by one. Does it count archived items, like the list?")
e=$(text five "The count skips empty carts. Does it count archived items, like the list?")
expect_contains "two texts that end with the same two words fail, naming the later one" "five.txt: ends the same way as $d" "$(result "$d" "$e")"
f=$(text six "Name this total. It reads like a count.")
g=$(text seven "The list hides archived items. Could this total skip them?")
expect_eq "texts that open and end differently pass" clean "$(result "$f" "$g")"
h=$(text eight "Fixed in abc123.")
i=$(text nine "Fixed in def456.")
expect_eq "one-sentence replies are left out of the set check" clean "$(result "$h" "$i")"
expect_eq "one text alone has nothing to share an opener with" clean "$(result "$a")"

# --- usage ---------------------------------------------------------------------------------------------
status=0; bash "$check" >/dev/null 2>&1 || status=$?
expect_eq "no argument is a usage error" 2 "$status"
status=0; bash "$check" "$work_dir/missing.txt" >/dev/null 2>&1 || status=$?
expect_eq "a missing file is a usage error" 2 "$status"

exit "$failures"

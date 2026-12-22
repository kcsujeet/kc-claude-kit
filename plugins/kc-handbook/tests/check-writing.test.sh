#!/usr/bin/env bash
# Tests scripts/check-writing.sh and kc-handbook:write-for-humans' boxes (§WH1 to §WH12): the worked example's
# bad text fails and its good text passes (both read from the skill's references/detail.md), each rule
# the script holds fails on a text that breaks only it, and a set shares no opener or closing shape.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
check=$plugin_dir/scripts/check-writing.sh
detail=$plugin_dir/skills/write-for-humans/references/detail.md
skill=$plugin_dir/skills/write-for-humans/SKILL.md
# shellcheck source=lib/box-text.sh
. "$tests_dir/lib/box-text.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ "$#" -eq 0 ] || printf '%s\n' "$@" | sed 's/^/     /'; failures=$((failures + 1)); }
expect_contains() { case "$3" in *"$2"*) pass "$1" ;; *) fail "$1" "missing: $2" "in: $3" ;; esac; }
# Runs the check; prints its output, or "clean" when it passes.
result() { local output status=0; output=$(bash "$check" "$@" 2>&1) || status=$?; if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi; }
text() { printf '%s\n' "$2" > "$work_dir/$1.txt"; echo "$work_dir/$1.txt"; }

# The first fenced block after the nth "- Bad:" / "- Good:" line of the detail file.
example() {
  awk -v marker="- $1:" -v want="$2" '
    $0 == marker { seen++ }
    seen == want && /^```/ { if (inside) exit; inside = 1; next }
    seen == want && inside { print }' "$detail"
}
example Bad 1 > "$work_dir/bad.txt"
example Good 1 > "$work_dir/good.txt"
[ -s "$work_dir/bad.txt" ] && [ -s "$work_dir/good.txt" ] || { fail "the worked example's bad and good text are in $detail"; exit 1; }

# --- the worked example (§WH1, §WH3, §WH5 are judged; this pair is how they are shown) -------------------
bad_output=$(result "$work_dir/bad.txt")
expect_contains "§WH1 §WH3 §WH5 the worked example's bad text fails: its paragraph is too long" "has a paragraph of 3 sentences" "$bad_output"
expect_contains "§WH4 the worked example's bad text fails: it says \"enqueued\"" 'uses the step word "enqueued"' "$bad_output"
expect_eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2" "actual:   $3"; fi; }
expect_eq "§WH1 §WH3 §WH5 §WH6 the worked example's good text passes" clean "$(result "$work_dir/good.txt")"
expect_eq "§WH1 the good text opens with what the reader sees, then the cause, then the fix" "3" "$(awk 'BEGIN{RS=""} END{print NR}' "$work_dir/good.txt")"

# --- each rule on its own ----------------------------------------------------------------------------
words() { seq 1 "$1" | sed 's/^/w/' | tr '\n' ' ' | sed 's/ $/./'; }
expect_contains "§WH2 a sentence of 26 words fails" "has a 26-word sentence" "$(result "$(text long "$(words 26)")")"
expect_eq "§WH2 a sentence of exactly 25 words passes" clean "$(result "$(text exact "$(words 25)")")"
expect_contains "§WH2 a bullet of 26 words fails" "has a 26-word sentence" "$(result "$(text bullet "- $(words 26)")")"

three="The receipt is slow. The attachments load first. The page waits for them."
expect_contains "§WH6 a paragraph of three sentences fails" "has a paragraph of 3 sentences" "$(result "$(text three "$three")")"
expect_eq "§WH6 the same three sentences in two paragraphs pass" clean "$(result "$(text split "The receipt is slow. The attachments load first.

The page waits for them.")")"
expect_eq "§WH6 --comments skips the paragraph rule" clean "$(result --comments "$(text comment "$three")")"
expect_eq "§WH6 a list of one-sentence bullets passes" clean "$(result "$(text bullets "Changes:
- The receipt loads faster.
- The attachments load last.
- The page shows a count.")")"
expect_eq "§WH6 sentences in a code block and in inline code are not counted" clean "$(result "$(text code "The fix is one line.

\`\`\`
First. Second. Third. Fourth.
\`\`\`
Run \`a. b. c. d.\` to see it.")")"
expect_eq "§WH6 e.g. and i.e. do not end a sentence" clean "$(result "$(text abbreviations "Use a plain word (e.g. starts, i.e. not queued). It reads better.")")"

for word in "enqueued" "enqueue" "dequeues" "instantiates" "invoked" "invoking"; do
  expect_contains "§WH4 the step word \"$word\" fails" "uses the step word" "$(result "$(text "step-$word" "The report is $word after the payment.")")"
done
expect_eq "§WH4 plain words for the same step pass" clean "$(result "$(text plain "The report starts after the payment finishes.")")"

# --- a set (§WH7) --------------------------------------------------------------------------------------
a=$(text one "Could we name this total? It reads like a count.")
b=$(text two "The list hides archived items. This total counts them.")
c=$(text three "Could we use the list helper here? It skips archived items.")
set_output=$(result "$a" "$b" "$c")
expect_contains "§WH7 two texts that open with the same two words fail, naming the later one" "three.txt: opens the same way as $a" "$set_output"
d=$(text four "The total is off by one. Does it count archived items, like the list?")
e=$(text five "The count skips empty carts. Does it count archived items, like the list?")
expect_contains "§WH7 two texts that end with the same two words fail, naming the later one" "five.txt: ends the same way as $d" "$(result "$d" "$e")"
f=$(text six "Name this total. It reads like a count.")
g=$(text seven "The list hides archived items. Could this total skip them?")
expect_eq "§WH7 texts that open and end differently pass" clean "$(result "$f" "$g")"
h=$(text eight "Fixed in abc123.")
i=$(text nine "Fixed in def456.")
expect_eq "§WH7 one-sentence replies are left out of the set check" clean "$(result "$h" "$i")"
expect_eq "§WH7 one text alone has nothing to share an opener with" clean "$(result "$a")"

# --- drafts (the input build-comment-payloads.sh takes) ------------------------------------------------
jq -n '[{path: "a.ts", line: 1, body: "**suggestion**:\nCould we name this total? It reads like a count."},
        {path: "b.ts", line: 2, body: "**nitpick**:\nCould we use the list helper here? It skips archived items."}]' > "$work_dir/drafts.json"
expect_contains "§WH7 drafts: two bodies with the same opener fail, the label line set aside" "draft 2: opens the same way as draft 1" "$(result --drafts "$work_dir/drafts.json")"
jq -n '[{path: "a.ts", line: 1, body: "**suggestion**:\nCould we name this total? It reads like a count. The list calls it visibleTotal."}]' > "$work_dir/one-draft.json"
expect_eq "§WH6 drafts: a three-sentence comment passes, a comment is one short paragraph" clean "$(result --drafts "$work_dir/one-draft.json")"
jq -n '[{path: "a.ts", line: 1, body: "**issue**:\nThe report is enqueued twice."}]' > "$work_dir/step-draft.json"
expect_contains "§WH4 drafts: a step word fails" 'draft 1: uses the step word "enqueued"' "$(result --drafts "$work_dir/step-draft.json")"
printf 'not json' > "$work_dir/bad.json"
expect_contains "a drafts file that is not JSON is refused" "not a JSON array" "$(result --drafts "$work_dir/bad.json")"

# --- usage ---------------------------------------------------------------------------------------------
status=0; bash "$check" >/dev/null 2>&1 || status=$?
expect_eq "no argument is a usage error" 2 "$status"
status=0; bash "$check" "$work_dir/missing.txt" >/dev/null 2>&1 || status=$?
expect_eq "a missing file is a usage error" 2 "$status"

# --- the skill's boxes: one line each, with their wording in the detail file ---------------------------
for id in §WH1 §WH2 §WH3 §WH4 §WH5 §WH6 §WH7 §WH8 §WH9 §WH10 §WH11 §WH12; do
  box=$(grep -E "^- \[ \] $id " "$skill" || true)
  if [ -z "$box" ]; then fail "$id is a box in SKILL.md"; continue; fi
  if [ "$(printf '%s' "$box" | LC_ALL=C wc -c | tr -d ' ')" -le 220 ]; then pass "$id is one line of at most 220 characters"; else fail "$id is over 220 characters"; fi
  if grep -qE "^### $id\\." "$detail"; then pass "$id has its section in references/detail.md"; else fail "$id has no section in references/detail.md"; fi
done
expect_contains "§WH8 the tone box names the user's own voice" "user's own voice" "$(box_text write-for-humans §WH8)"
expect_contains "§WH9 the proof box says the result and nothing after it" "nothing after it" "$(box_text write-for-humans §WH9)"
expect_contains "§WH10 a message sent as the user waits for approval of the exact text" "exact final text they saw" "$(box_text write-for-humans §WH10)"

exit "$failures"

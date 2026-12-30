#!/usr/bin/env bash
# Tests skills/write-for-humans/scripts/check-writing.sh: each rule it holds fails on a text that breaks only
# that rule, and a set of texts shares no opening or closing words.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
check=$plugin_dir/skills/write-for-humans/scripts/check-writing.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

# Runs the check; prints its output, or "clean" when it passes.
run_check() { local output status=0; output=$(bash "$check" "$@" 2>&1) || status=$?; if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi; }
write_text() { printf '%s\n' "$2" > "$work_dir/$1.txt"; echo "$work_dir/$1.txt"; }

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

while IFS='|' read -r word sentence; do
  expect_contains "the code word \"$word\" fails in a comment" "uses the code word \"$word\"" "$(run_check --comments "$(write_text jargon "$sentence")")"
done <<'SENTENCES'
early return|An early return would replace it.
ternary|This ternary is hard to read.
spreads|This line spreads an object.
memoizes|The compiler memoizes this.
undefined|Leave it undefined, with no search.
SENTENCES
expect_eq "plain words for the same ask pass" clean "$(run_check --comments "$(write_text plain-ask "Please use a simple \`if\` here. The long \`? :\` is hard to read.")")"
expect_eq "a code word inside inline code passes" clean "$(run_check --comments "$(write_text coded-word "The page shows \`undefined\` as the name.")")"
expect_eq "code words are only checked in comments" clean "$(run_check "$(write_text ternary-text "The guide bans a nested ternary.")")"
for pointer in "in both places" "the latter" "respectively"; do
  expect_contains "the pointer \"$pointer\" fails" "points with \"$pointer\"" "$(run_check --comments "$(write_text pointer "Keep the check once, and use it $pointer.")")"
done
expect_eq "naming the two places passes" clean "$(run_check --comments "$(write_text named-places "Keep the check in the form, and read it from the list.")")"

# --- a sweeping claim needs something to back it --------------------------------------------------------
for claim in "Nothing else changed." "No tests were dropped." "The export works everywhere." "No customer data was lost." "The form is fully tested."; do
  expect_contains "the claim \"$claim\" alone fails" "with nothing to back it" "$(run_check "$(write_text claim "$claim")")"
done
expect_eq "a claim with a number beside it passes" clean "$(run_check "$(write_text counted "No tests were dropped. The suite had 412 checks and has 415 now.")")"
expect_eq "a claim with a link beside it passes" clean "$(run_check "$(write_text linked "Nothing was lost, as [the comparison](https://example.com/run) shows.")")"
expect_contains "a number in another paragraph does not back the claim" "with nothing to back it" "$(run_check "$(write_text apart "The page loads in 2 seconds.

Nothing else changed.")")"
expect_eq "a number in inline code backs a claim" clean "$(run_check "$(write_text coded "No tests were dropped: the runner prints \`415 passed\`.")")"
for sentence in "The import form is not fully tested yet." "It does not work everywhere." "It doesn't work everywhere."; do
  expect_eq "saying what is missing passes: $sentence" clean "$(run_check "$(write_text partly-done "$sentence")")"
done
expect_eq "a quoted claim is only an example" clean "$(run_check "$(write_text quoted 'The check flags "nothing was lost" and claims like it.')")"
expect_eq "a bare address beside a claim backs it" clean "$(run_check "$(write_text bare "Nothing was lost, see https://example.com/run for the comparison.")")"
linked_problem=$(run_check "$(write_text long-link "[$(make_sentence 26)](https://example.com/run)")")
expect_eq "a problem is printed without the hidden mark" "$linked_problem" "$(printf '%s' "$linked_problem" | tr -d '\001')"
expect_contains "a linked sentence still ends its sentence" "has a paragraph of 3 sentences" "$(run_check "$(write_text linked-sentence "[The job failed.](https://example.com/run) It ran out of memory. The retry passed.")")"
expect_eq "a plain statement of what changed passes" clean "$(run_check "$(write_text modest "The export form changed. The import form was not checked.")")"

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

index=0
for said in "This does not close ABC-1." "It doesn't fix ABC-12." "This will not resolve #42." "Never closes a/shop#7." "Merging this cannot close ABC-1." "It does not yet fix https://github.com/a/shop/issues/9." "This does not close [ABC-1](https://example.test/1)."; do
  index=$((index + 1))
  expect_contains "a negated closing word fails: $said" "still links the number" "$(run_check "$(write_text "negated-$index" "$said")")"
done
for said in "This fixes ABC-1." "ABC-1 stays open." "It does not fix the rounding." "It does not fix UTF-8 names." "We cannot resolve top-5 lists." "It never fixes sha-256 sums." "It does not fix ISO-8601 dates." "This does not close the menu on page 2." "The words \`does not close ABC-1\` link it."; do
  index=$((index + 1))
  expect_eq "it passes: $said" clean "$(run_check "$(write_text "negated-$index" "$said")")"
done

exit "$failures"

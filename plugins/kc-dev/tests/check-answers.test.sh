#!/usr/bin/env bash
# Tests skills/review/scripts/check-answers.sh: a scan hit nobody answered, a finding the report leaves out or drops
# without proof, and an excuse given for a hit are each named, and a review that answers everything passes and is recorded.
# shellcheck disable=SC2016 # the backticks around a path are part of the text
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
check=$plugin_dir/skills/review/scripts/check-answers.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

run_check() { local output status=0; output=$(bash "$check" "$@" 2>&1) || status=$?; if [ "$status" -eq 0 ]; then echo clean; else printf '%s\n' "$output"; fi; }
# start_review: a folder with five hits of two scans, all answered, one finding, and a report that holds it.
start_review() {
  rm -rf "$work_dir/review"
  mkdir "$work_dir/review"
  cat > "$work_dir/review/scans.txt" <<'SCANS'
## naming-and-or-chains (3)
[1] src/orders/form.ts:8:   const isLate = isOpen && Boolean(due && sent && due < sent)
[2] src/orders/form.ts:12:   enabled: !isNew || isLate
[3] src/orders/list.ts:4:   if (isOpen && hasItems) {
## clarity-as-casts (2)
[4] src/orders/list.ts:9:   const id = raw as string
[5] ... 7 more: bash "scans/clarity/as-casts.sh" "change.diff"
SCANS
  printf '1-2 finding src/orders/form.ts:8\n3 fine: two named conditions, read on sight\n' > "$work_dir/review/answers-rules.txt"
  printf '4, 5 fine: the library types it as unknown\n' > "$work_dir/review/answers-bugs-1.txt"
  printf -- '- 🟡 `src/orders/form.ts:8` Four conditions in one. Name each.\n' > "$work_dir/review/findings-rules.md"
  printf 'none\n' > "$work_dir/review/findings-bugs-1.md"
  printf -- '- 🟡 `src/orders/form.ts:8` Hard to read. Name each part.\n  Same: none: one long condition\n\n%s\n' "$foot" > "$work_dir/report.md"
}
scan_section='**Scan hits that are not the rule'"'"'s case:**
- `naming-and-or-chains`: 1, two named conditions
- `clarity-as-casts`: 2, the library types it'
checked='**Tried:** opened the form
**Guides read:** none in this repo'
foot="$checked
$scan_section"
review=$work_dir/review
report=$work_dir/report.md

start_review
expect_eq "every hit answered and every finding reported passes" clean "$(run_check "$review" "$report")"

rm "$review/answers-rules.txt"
output=$(run_check "$review" "$report")
expect_contains "a hit nobody answered is named with its line" "hit 2 has no answer: naming-and-or-chains: src/orders/form.ts:12:" "$output"
expect_eq "and only those" 3 "$(grep -c 'has no answer' <<< "$output")"

start_review
sed -i.bak 's/^4, 5/4/' "$review/answers-bugs-1.txt"
expect_contains "the hits a scan left out need an answer too" "hit 5 has no answer" "$(run_check "$review")"

start_review
printf -- '- Nothing found.\n\n%s\n' "$foot" > "$report"
expect_contains "a finding the report leaves out is named" "src/orders/form.ts:8 is not in the report" "$(run_check "$review" "$report")"
expect_eq "without a report only the answers are checked" clean "$(run_check "$review")"
# write_dropped <entry>: a report whose only finding is under Dropped.
write_dropped() { printf -- '**Dropped:** %s\n\n%s\n' "$1" "$foot" > "$report"; run_check "$review" "$report"; }
dropped='`src/orders/form.ts:8` four conditions'
expect_eq "one dropped with a test's line passes" clean "$(write_dropped "$dropped. Proof: "'`tests/form.test.ts:4` holds it')"
expect_eq "with a link" clean "$(write_dropped "$dropped. Proof: https://example.test/docs")"
expect_eq "with a command that was run" clean "$(write_dropped "$dropped. Proof: "'`grep -rn isLate src` finds none')"
expect_eq "with a script that was run" clean "$(write_dropped "$dropped. Proof: "'`./bin/check tests/form.test.ts` passes')"
expect_eq "with a quoted pattern" clean "$(write_dropped "$dropped. Proof: "'`grep "is late"` is empty')"
for words in 'make no sense' 'go away' 'sh it is fine' 'nosuchprogram -x src/a.ts'; do
  expect_contains "plain words are no command: $words" "has no proof" "$(write_dropped "$dropped. Proof: \`$words\`")"
done
expect_eq "with proof on the next line" clean "$(write_dropped "$(printf '%s\n  Proof: `src/orders/due.ts:2`' "$dropped")")"
expect_contains "one dropped with a reason only is named" "src/orders/form.ts:8 has no proof" "$(write_dropped "$dropped: the names say it all")"
expect_contains "its own line is no proof" "has no proof" "$(write_dropped "$dropped. Proof: "'`src/orders/form.ts:8`')"
expect_contains "one word in backticks is no command" "has no proof" "$(write_dropped "$dropped. Proof: "'`isLate`')"
expect_contains "each bullet under Dropped needs its own" "src/orders/b.ts:2 has no proof" \
  "$(write_dropped "$(printf '\n- %s Proof: https://example.test\n- `src/orders/b.ts:2` no' "$dropped")")"
expect_eq "nothing dropped needs no proof" clean "$(printf -- '- 🟡 `src/orders/form.ts:8` Hard.\n  Same: none: one\n**Dropped:** none\n%s\n' "$foot" > "$report"; run_check "$review" "$report")"
echo '- 🟡 `src/orders/form.ts:88` Hard to read.' > "$report"
expect_contains "a longer line number is another place" "is not in the report" "$(run_check "$review" "$report")"
echo '- 🟡 `old/src/orders/form.ts:8` Hard to read.' > "$report"
expect_contains "a longer path is another file" "is not in the report" "$(run_check "$review" "$report")"

for excuse in 'small' 'Too minor.' "it's a nit" 'out of scope here' 'it was already there before this change' 'pre-existing' \
  'the rest of the code does it too' 'the codebase does this' 'same as elsewhere' 'it only reads a constant' 'only does one thing' \
  'ok' 'fine' 'matches the codebase' 'not worth changing' 'not worth fixing' 'small, and fine'; do
  start_review
  printf '3 fine: %s\n1-2 finding src/orders/form.ts:8\n' "$excuse" > "$review/answers-rules.txt"
  expect_contains "an excuse is refused: $excuse" "does not say why the line is right" "$(run_check "$review")"
done
for reason in 'the smallest value is 1, so it cannot be zero' 'a minority of rows have it, and each is handled' 'a small integer by the column type' \
  'the scope is one request' 'only the owner reaches this line' \
  'it only runs once, at start-up' 'it only reads the row, and the lock is taken in the caller' 'this only runs in tests' 'it only matches inside a comment' \
  'pre-existing constant reused by name, so it is not a copy' 'it only reads a constant, so no request reaches it'; do
  start_review
  printf '3 fine: %s\n1-2 finding src/orders/form.ts:8\n' "$reason" > "$review/answers-rules.txt"
  expect_eq "a reason that holds the letters passes: $reason" clean "$(run_check "$review")"
done

start_review
run_check "$review" > /dev/null
expect_eq "the hits set aside are counted by scan" '- `clarity-as-casts`: 2: the library types it as unknown
- `naming-and-or-chains`: 1: two named conditions, read on sight' "$(cat "$review/not-findings.md")"
sed -i.bak '/clarity-as-casts/d' "$report"
expect_contains "a scan the report leaves out of them is named" "does not name clarity-as-casts" "$(run_check "$review" "$report")"
printf -- '\n**Tried:** clarity-as-casts\n' >> "$report"
expect_contains "naming it elsewhere does not count" "does not name clarity-as-casts" "$(run_check "$review" "$report")"

# A report with no problem left records the review.
start_review
repo=$work_dir/recorded
git init -q -b main "$repo"
git -C "$repo" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
sha=$(git -C "$repo" rev-parse HEAD)
printf '%s\tfeature\n' "$sha" > "$review/head.txt"
printf 'src/a.ts\nsrc/b.ts\n' > "$review/files.txt"
record=$repo/.git/kc-dev/reviewed
is_recorded() { [ -e "$record" ] && echo yes || echo no; }
(cd "$repo" && run_check "$review") > /dev/null
expect_eq "without a report nothing is recorded" no "$(is_recorded)"
printf -- '- Nothing.\n' > "$work_dir/bare.md"
(cd "$repo" && run_check "$review" "$work_dir/bare.md") > /dev/null
expect_eq "a report with a problem records nothing" no "$(is_recorded)"
sed '/^\*\*Tried/d' "$report" > "$work_dir/untried.md"
expect_contains "a report with no Tried line is named" 'no filled "**Tried:**" line' "$(cd "$repo" && run_check "$review" "$work_dir/untried.md")"
sed 's/^\*\*Guides read:.*/**Guides read:**/' "$report" > "$work_dir/unread.md"
expect_contains "an empty Guides line is named" 'no filled "**Guides read:**" line' "$(cd "$repo" && run_check "$review" "$work_dir/unread.md")"
mv "$review"/findings-* "$work_dir/"
expect_contains "a review with no reviewer is named" "no reviewer saved a findings" "$(cd "$repo" && run_check "$review" "$report")"
expect_eq "and records nothing" no "$(is_recorded)"
mv "$work_dir"/findings-*.md "$review/"
(cd "$repo" && run_check "$review" "$report") > /dev/null
expect_eq "a clean one records each file with the commit and branch" "$(printf '%s\tfeature\tsrc/a.ts\n%s\tfeature\tsrc/b.ts' "$sha" "$sha")" "$(cat "$record")"
rm "$record"
printf '0000000000000000000000000000000000000000\tfeature\n' > "$review/head.txt"
output=$(cd "$repo" && run_check "$review" "$report")
expect_contains "a repo without the reviewed commit says so" "does not have commit" "$output"
rm "$review/head.txt"
(cd "$repo" && run_check "$review" "$report") > /dev/null
expect_eq "with no head file nothing is recorded" no "$(is_recorded)"

# Dropped findings are found however the section is written.
for heading in '**Dropped:**\n\n- ' '### Dropped\n- ' '### Dropped\n\n- ' '- **Dropped:** '; do
  start_review
  # shellcheck disable=SC2059 # the heading holds the line breaks
  printf -- "${heading}\`src/orders/form.ts:8\` do not care\n$foot\n" > "$report"
  expect_contains "an unproven drop is named after: $heading" "form.ts:8 has no proof" "$(run_check "$review" "$report")"
done
start_review
printf -- '**Dropped:**\n\n- `src/orders/form.ts:8` no. Proof: https://example.test\n\n- `src/orders/b.ts:2` no\n%s\n' "$foot" > "$report"
expect_contains "an entry after an empty line needs its own proof" "src/orders/b.ts:2 has no proof" "$(run_check "$review" "$report")"
printf -- '**Dropped:** `src/orders/form.ts:8` no. Proof: https://example.test\n\n`src/orders/b.ts:2` no\n%s\n' "$foot" > "$report"
expect_contains "so does a paragraph after it" "src/orders/b.ts:2 has no proof" "$(run_check "$review" "$report")"
expect_contains "a text that starts with none is an entry" "has no proof" "$(write_dropped "none of this holds, \`src/orders/form.ts:8\` is fine")"
expect_contains "two words that start with no program are no command" "has no proof" "$(write_dropped "$dropped. Proof: "'`not my problem`')"
expect_eq "a file with no ending is a place" clean "$(write_dropped "$dropped. Proof: "'`Gemfile:12` pins it')"
start_review
sed '/Scan hits/,$d' "$report" > "$work_dir/unlisted.md"
expect_contains "a missing section is printed to add" 'add to the report:
**Scan hits that are not the rule'"'"'s case:**
- `clarity-as-casts`: 2' "$(run_check "$review" "$work_dir/unlisted.md")"

start_review
printf -- '- 🟠 `src/orders/pay.ts:3` A failed payment is lost.\n' > "$review/findings-bugs-2.md"
expect_contains "a finding no scan pointed at counts too" "findings-bugs-2.md: src/orders/pay.ts:3 is not in the report" "$(run_check "$review" "$report")"
printf -- '- 🟡 `%s/checkout/src/orders/form.ts:8` Hard to read.\n' "$review" > "$review/findings-bugs-2.md"
expect_eq "a full path into the checkout is read from the repo root" clean "$(run_check "$review" "$report")"
printf -- '- 🟡 The names are unclear.\n' > "$review/findings-bugs-2.md"
expect_contains "a finding without a place is named" "a finding names no" "$(run_check "$review" "$report")"

start_review
echo '1-5 fine: looks right' > "$review/answers-rules.txt"
expect_contains "one reason for hits of two scans fails" "gives hits of 2 scans one answer" "$(run_check "$review")"
echo '1-3 fine:' > "$review/answers-rules.txt"
expect_contains "an answer without a reason fails" "cannot read \"1-3 fine:\"" "$(run_check "$review")"
echo '1-3 finding' > "$review/answers-rules.txt"
expect_contains "a finding without its place fails" "cannot read \"1-3 finding\"" "$(run_check "$review")"
printf '1-3 fine: named conditions\n9 fine: no such hit\n' > "$review/answers-rules.txt"
expect_contains "a number that is no hit fails" "there is no hit 9" "$(run_check "$review")"

# The search for the same cause runs in the review's checkout, over the changed files unless the finding names others.
start_checkout() {
  start_review
  mkdir -p "$review/checkout/src/orders" "$review/checkout/src/app/[shop]"
  git -C "$review/checkout" init -q
  printf 'const isTotalTyped = total.isDirty\nconst isNoteTyped = note.isDirty\n' > "$review/checkout/src/orders/form.ts"
  printf 'const isPageTyped = page.isDirty\n' > "$review/checkout/src/app/[shop]/page.ts"
  printf 'src/orders/form.ts\n' > "$review/files.txt"
  printf -- '- 🟠 `src/orders/form.ts:1` The total stops following.\n' > "$review/findings-rules.md"
  sed -i.bak 's/form.ts:8/form.ts:1/' "$review/answers-rules.txt"
}
# check_same <same line>: the finding on line 1 with this line under it.
check_same() { printf -- '- 🟠 `src/orders/form.ts:1` The total stops following.\n%s\n\n%s\n' "$1" "$foot" > "$report"; run_check "$review" "$report"; }

start_checkout
expect_contains "a finding without a search is named" "form.ts:1: say what to search for" "$(check_same '')"
expect_eq "the same cause on another line of the file is named" \
  'src/orders/form.ts:1: `isDirty` is also at src/orders/form.ts:2; add it to the finding, or say why it is fine there' "$(check_same '  Same: `isDirty`')"
expect_eq "one that is named passes" clean "$(check_same '  Same: `isDirty`; `src/orders/form.ts:2` is fine: nothing fills the note in')"
expect_eq "so does one inside a range" clean "$(check_same '  Same: `isDirty`, all of `src/orders/form.ts:1-2`')"
expect_contains "a named folder is searched too, brackets and all" 'is also at src/app/[shop]/page.ts:1' \
  "$(check_same '  Same: `isDirty` in `src/orders`, `src/app/[shop]`; `src/orders/form.ts:2` is fine: not filled in')"
expect_contains "a star searches by pattern" 'is also at src/app/[shop]/page.ts:1' "$(check_same '  Same: `isDirty` in `src/**/*.ts`')"
expect_contains "a search that misses the finding's own file is wrong" 'does not find src/orders/form.ts' "$(check_same '  Same: `isTouched`')"
expect_contains "a broken regex says so" 'git cannot search for `(isDirty`' "$(check_same '  Same: `(isDirty`')"
expect_eq "nothing to search for needs a reason" clean "$(check_same '  Same: none: a missing test')"
expect_contains "no reason fails" "say what to search for" "$(check_same '  Same: none')"
expect_contains "the search of another finding does not count" "form.ts:1: say what to search for" "$(check_same "$(printf -- '- 🟡 `src/orders/form.ts:2` Unclear name.\n  Same: none: one name')")"
expect_contains "every folder of a list counts" 'is also at src/app/[shop]/page.ts:1' "$(check_same "$(printf '  Same: `isDirty`\n  in `src/orders`,`src/orders/form.ts` and `src/app`; `src/orders/form.ts:2` is fine: no')")"
expect_contains "brackets beside a star are plain" 'is also at src/app/[shop]/page.ts:1' "$(check_same '  Same: `isDirty` in `src/orders`, `src/app/[shop]/*.ts`; `src/orders/form.ts:2` is fine: no')"
expect_contains "a folder that is not there is named" 'there is no file at src/order to search' "$(check_same '  Same: `isDirty` in `src/orders`, `src/order`')"
expect_eq "a place after the folder is an answer" clean "$(check_same '  Same: `isDirty` in `src/orders`, `src/orders/form.ts:2` is fine: not filled in')"
expect_contains "a dot is the whole repo" 'is also at src/app/[shop]/page.ts:1' "$(check_same '  Same: `isDirty` in `.`; `src/orders/form.ts:2` is fine: no')"
printf 'isDirty\0' > "$review/checkout/src/orders/logo.png"
expect_eq "a binary file is not searched" clean "$(check_same '  Same: `isDirty` in `src/orders`; `src/orders/form.ts:2` is fine: no')"
git -C "$review/checkout" config color.ui always
expect_eq "color in git's own settings changes nothing" clean "$(check_same '  Same: `isDirty`; `src/orders/form.ts:2` is fine: no')"
expect_contains "a search under the next bullet is not this finding's" "say what to search for" "$(check_same "$(printf -- '- Note.\n  Same: none: a note')")"
for finding in '- **🟠** `src/orders/form.ts:1` Bold mark.' '1. 🟠 `src/orders/form.ts:1` Numbered.' '  - 🟠 `src/orders/form.ts:1` Indented.' '### 🟠 `src/orders/form.ts:1-2` A heading.'; do
  echo "$finding" > "$report"
  expect_contains "it is a finding too: $finding" "form.ts:1: say what to search for" "$(run_check "$review" "$report")"
done
printf -- '- 🟠 The total stops.\n**Dropped:** `src/orders/form.ts:1` no\n' > "$report"
expect_contains "a finding in the report names its place" 'a finding without a `path:line`' "$(run_check "$review" "$report")"
for number in $(seq 30); do echo "const typed$number = field$number.isDirty"; done >> "$review/checkout/src/orders/form.ts"
expect_contains "too many lines ask for a more exact search" "is on 32 lines" "$(check_same '  Same: `isDirty`')"
expect_eq "a finding under Dropped needs no search" clean "$(printf '**Dropped:** `src/orders/form.ts:1` does not hold. Proof: https://example.test\n%s\n' "$foot" > "$report"; run_check "$review" "$report")"
expect_eq "nor does one listed under it with its mark" clean "$(printf '**Dropped:**\n- 🟠 `src/orders/form.ts:1` does not hold. Proof: https://example.test\n%s\n' "$foot" > "$report"; run_check "$review" "$report")"

# Without a checkout of its own, the review is of the repo it runs in.
start_checkout
mv "$review/checkout" "$work_dir/repo"
expect_contains "the current repo is searched" "is also at src/orders/form.ts:2" "$(cd "$work_dir/repo/src" && check_same '  Same: `isDirty`')"
expect_contains "outside a repo it says so" "cannot search outside a git repo" "$(cd "$work_dir" && GIT_CEILING_DIRECTORIES=$(dirname "$work_dir") check_same '  Same: `isDirty`')"

start_review
: > "$review/scans.txt"
rm "$review"/answers-*
expect_eq "a change with no hits needs no answers" clean "$(run_check "$review" "$report")"

status=0; bash "$check" > /dev/null 2>&1 || status=$?
expect_eq "no folder is a usage error" 2 "$status"
status=0; bash "$check" "$work_dir" > /dev/null 2>&1 || status=$?
expect_eq "a folder without scans.txt is a usage error" 2 "$status"

exit "$failures"

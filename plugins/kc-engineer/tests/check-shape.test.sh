#!/usr/bin/env bash
# Tests skills/shape-the-change/scripts/check-shape.sh (§SH1 to §SH17): the template in the skill
# passes; each dimension line needs evidence (a search whose hit count is run again for Existing, a path:line
# that exists, a number, or n/a with a reason) and its own label; a trivial declaration still answers Existing
# and Scope; a unit with two review findings needs a reopened line; each box removed, unticked or left short fails; fewer than two shapes, a pick that names
# no shape or gives no reason, a flag line missing a field, a decided-by naming the agent, a yes
# flag justified by a data or deploy gap only, a failure line with no signal and an approval with
# no quoted words each fail; a flag that also names a product rollout passes; the one-line trivial
# declaration passes and fails without any of its three phrases or its reason.
# Boxes held here: §SH1 need; §SH2 existing; §SH3 ownership; §SH4 simplicity; §SH5 scale; §SH6 correctness; §SH7 data; §SH8 compatibility; §SH9 performance; §SH10 security; §SH11 failure; §SH12 testability; §SH13 user; §SH14 convention; §SH15 cost to keep; §SH16 scope; §SH17 approval; the approach boxes §SH18, §SH19, §SH20 and §SH21 are walked by the person reviewing and counted by process-skills-steps.test.sh.
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
checker="$plugin_dir/skills/shape-the-change/scripts/check-shape.sh"
skill="$plugin_dir/skills/shape-the-change/SKILL.md"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
root_dir="$work_dir/repo"
mkdir -p "$root_dir"

failures=0
passes=0

awk '/^```markdown$/ { inside = 1; next } inside && /^```$/ { exit } inside' "$skill" > "$work_dir/passing.md"

# expect_verdict <pass|fail> <label> <file> [problem text the output must contain]; extra checker arguments in
# the array checker_args, the repo root in root_dir.
checker_args=()
expect_verdict() {
  local expectation=$1 label=$2 file=$3 needle=${4:-} output status verdict
  output=$(bash "$checker" "$file" --root "$root_dir" ${checker_args[@]+"${checker_args[@]}"} 2>&1); status=$?
  verdict=pass
  [ "$status" -eq 0 ] || verdict=fail
  if [ "$verdict" = "$expectation" ] && { [ -z "$needle" ] || printf '%s' "$output" | grep -qF -- "$needle"; }; then
    echo "ok   $label"; passes=$((passes + 1))
  else
    echo "FAIL $label: expected $expectation containing '$needle', got $verdict: $output"; failures=$((failures + 1))
  fi
}

# make_variant <name> <sed expression>: the passing file with one edit.
make_variant() { sed -E "$2" "$work_dir/passing.md" > "$work_dir/$1.md"; }

expect_verdict pass "§SH1-§SH17 filled: the skill's template passes" "$work_dir/passing.md"

# A change a person sees (§SH13 not n/a) needs a design line: a link, or none with the person's words.
grep -v '^- design:' "$work_dir/passing.md" > "$work_dir/no-design.md"
expect_verdict fail "§SH13 a visible change with no design line fails" "$work_dir/no-design.md" "design: this change shows a person something"
make_variant design-none-bare 's|^- design:.*|- design: none|'
expect_verdict fail "a design of none with no quoted words fails" "$work_dir/design-none-bare.md" "design: none needs"
make_variant design-none-quoted 's|^- design:.*|- design: none: "no mock exists, build from the plan"|'
expect_verdict pass "a design of none with the person's words passes" "$work_dir/design-none-quoted.md"
# L14: a missing design never blocks coding: the agent looks for one itself and writes where it looked.
make_variant design-none-found 's|^- design:.*|- design: none found: looked in the ticket, its description and its project|'
expect_verdict pass "design: none found with the places looked in passes, with no quote" "$work_dir/design-none-found.md"
make_variant design-none-found-bare 's|^- design:.*|- design: none found|'
expect_verdict fail "design: none found with no places is refused" "$work_dir/design-none-found-bare.md" "design: none found needs where you looked"
make_variant design-none-found-one 's|^- design:.*|- design: none found: nowhere|'
expect_verdict fail "design: none found with one word of places is refused" "$work_dir/design-none-found-one.md" "design: none found needs where you looked"
expect_verdict fail "no design line at all is still refused" "$work_dir/no-design.md" "design: this change shows a person something"
expect_verdict pass "a linked design passes" "$work_dir/passing.md"

# The plan (approval, paths, steps) is graded by kc-process's process-plan.sh check.
grep -v '^## Plan' "$work_dir/passing.md" | grep -v '^- step\|^- path' > "$work_dir/no-plan.md"
expect_verdict fail "a shape with no steps is refused" "$work_dir/no-plan.md" "plan: step review: 0 lines"
expect_verdict fail "a shape with no path is refused" "$work_dir/no-plan.md" 'plan: no "- path:'
grep -v '^- step walk' "$work_dir/passing.md" > "$work_dir/no-walk-step.md"
expect_verdict fail "a shape missing one step is refused" "$work_dir/no-walk-step.md" "plan: step walk: 0 lines"
make_variant step-bad-value 's|^- step review: 1|- step review: 5|'
expect_verdict fail "a step with a value outside its set is refused" "$work_dir/step-bad-value.md" "step review: value '5'"
make_variant step-ledger 's|^- step rework:|- step ledger:|'
expect_verdict fail "the removed ledger step is refused" "$work_dir/step-ledger.md" "step ledger: not a plan step"

make_variant no-screen 's|(§SH13 user:.*[|] evidence:).*|\1 n/a: no screen changes at all|'
grep -v '^- design:' "$work_dir/no-screen.md" > "$work_dir/no-screen-no-design.md"
expect_verdict pass "§SH13 a change no person sees needs no design line" "$work_dir/no-screen-no-design.md"

for box in §SH1 §SH2 §SH3 §SH4 §SH5 §SH6 §SH7 §SH8 §SH9 §SH10 §SH11 §SH12 §SH13 §SH14 §SH15 §SH16 §SH17; do
  grep -v "$box " "$work_dir/passing.md" > "$work_dir/missing-$box.md"
  expect_verdict fail "$box removed is reported" "$work_dir/missing-$box.md" "$box: missing"
done
make_variant unticked 's/^- \[x\] §SH3/- [ ] §SH3/'
expect_verdict fail "an unticked box fails" "$work_dir/unticked.md" "§SH3: the box is not ticked"
make_variant short 's/^(- \[x\] §SH1 need:).*/\1 reports. | evidence: 3 readers/'
expect_verdict fail "a one-word answer fails" "$work_dir/short.md" "§SH1: the answer is under 4 words"
make_variant short-facts 's/^(- \[x\] §SH7 data:).*/\1 stored. | evidence: 1 column/'
expect_verdict fail "§SH7 with a one-word answer fails" "$work_dir/short-facts.md" "§SH7: the answer is under 4 words"
make_variant fill-in 's/^(- \[x\] §SH5 .*) \| evidence/\1 fill in later | evidence/'
expect_verdict fail "a fill in fails" "$work_dir/fill-in.md" "§SH5: unfinished"
awk '{ print } /§SH3 ownership/ { print }' "$work_dir/passing.md" > "$work_dir/twice.md"
expect_verdict fail "a box listed twice fails" "$work_dir/twice.md" "§SH3: listed 2 times"
make_variant tbd 's/^(- \[x\] §SH5 .*) \| evidence/\1 TBD | evidence/'
expect_verdict fail "a TBD fails" "$work_dir/tbd.md" "§SH5: unfinished"

grep -v 'shape B:' "$work_dir/passing.md" > "$work_dir/one-shape.md"
expect_verdict fail "§SH4 with one shape fails" "$work_dir/one-shape.md" "compare at least 2 shapes"
grep -v '  - pick:' "$work_dir/passing.md" > "$work_dir/no-pick.md"
expect_verdict fail "§SH4 with no pick fails" "$work_dir/no-pick.md" "no \"- pick:"
make_variant bad-pick 's/- pick: B,/- pick: Z,/'
expect_verdict fail "a pick naming no shape fails" "$work_dir/bad-pick.md" "the pick must start with the label of a shape"
make_variant no-reason 's/- pick: B,.*/- pick: B/'
expect_verdict fail "a pick with no reason fails" "$work_dir/no-reason.md" "the pick needs its reason"

grep -v '  - flag:' "$work_dir/passing.md" > "$work_dir/no-flag.md"
expect_verdict fail "§SH8 with no flag line fails" "$work_dir/no-flag.md" "no flag line"
make_variant flag-fields 's/ \| decided-by: shop owner$//'
expect_verdict fail "a flag line missing decided-by fails" "$work_dir/flag-fields.md" "flag line must read"
make_variant flag-agent 's/decided-by: shop owner/decided-by: claude/'
expect_verdict fail "a flag decided by the agent fails" "$work_dir/flag-agent.md" "not the agent"
make_variant flag-nobody 's/decided-by: shop owner/decided-by:/'
expect_verdict fail "a flag with an empty decided-by fails" "$work_dir/flag-nobody.md" "not the agent"
make_variant flag-production 's/\| no \| reason: readers tolerate empty rows, so there is no data gap to hide/| yes | reason: backfill of production rows is not finished yet/'
expect_verdict fail "a yes flag naming production is still a data gap" "$work_dir/flag-production.md" "data or deploy gap only"
make_variant flag-product 's/\| yes \| reason: customers get it gradually, starting with one pilot storefront/| yes | reason: a product rollout decision for the owner, after the backfill/'
expect_verdict pass "a flag naming a product rollout passes" "$work_dir/flag-product.md"
make_variant flag-short-reason 's/\| no \| reason: readers tolerate empty rows, so there is no data gap to hide/| no | reason: all safe/'
expect_verdict fail "a flag with a two-word reason fails" "$work_dir/flag-short-reason.md" "no reason of at least 3 words"
make_variant flag-gap 's/\| no \| reason: readers tolerate empty rows, so there is no data gap to hide/| yes | reason: the readers wait for the backfill to finish before they are used/'
expect_verdict fail "a yes flag covering only a data gap fails" "$work_dir/flag-gap.md" "data or deploy gap only"
make_variant flag-deploy 's/\| yes \| reason: customers get it gradually, starting with one pilot storefront/| yes | reason: the code has to deploy before the migration runs/'
expect_verdict fail "a yes flag covering only a deploy order fails" "$work_dir/flag-deploy.md" "data or deploy gap only"
make_variant flag-both 's/\| yes \| reason: customers get it gradually, starting with one pilot storefront/| yes | reason: customers get it gradually while the backfill runs behind a pilot/'
expect_verdict pass "a flag with a product rollout reason passes" "$work_dir/flag-both.md"
make_variant flag-no-gap 's/\| no \| reason: readers tolerate empty rows, so there is no data gap to hide/| no | reason: the backfill is safe to run while the old readers stay live/'
expect_verdict pass "a no flag naming a backfill passes" "$work_dir/flag-no-gap.md"

grep -v '  - failure:' "$work_dir/passing.md" > "$work_dir/no-failure.md"
expect_verdict fail "§SH11 with no failure line fails" "$work_dir/no-failure.md" "no failure line"
make_variant no-signal 's/ \| noticed-by: .*$//'
expect_verdict fail "a failure with no signal fails" "$work_dir/no-signal.md" "failure line must read"
make_variant no-quote 's/^(- \[x\] §SH17 approval:).*/\1 the owner agreed in chat/'
expect_verdict fail "an approval without quoted words fails" "$work_dir/no-quote.md" "quote the approval words"
make_variant one-word-quote 's/^(- \[x\] §SH17 approval:).*/\1 "ok" said the shop owner in chat/'
expect_verdict fail "a one-word quote fails" "$work_dir/one-word-quote.md" "at least 2 words"

# A trivial declaration: its first line, then Existing and Scope.
trivial_plan='- [x] §SH17 approval: "yes, go ahead with the rounding fix"
- path: src/
- step review: 1 | reason: a one-line fix
- step walk: skip | reason: no screen changes
- step video: skip | reason: no screen changes
- step rework: skip | reason: small change'
trivial_tail='existing: search: grep -rn "roundTotal" src => 0 hits
scope: 1 file, the total formatter'
write_trivial() { printf '%s\n%s\n%s\n' "$2" "$trivial_tail" "$trivial_plan" > "$work_dir/$1.md"; }
write_trivial trivial 'trivial: no new storage, no new unit, no behaviour move: fixes the rounding of one displayed total'
expect_verdict pass "the trivial declaration with Existing and Scope passes" "$work_dir/trivial.md"
write_trivial trivial-storage 'trivial: no new unit, no behaviour move: fixes the rounding of one displayed total'
expect_verdict fail "trivial without \"no new storage\" fails" "$work_dir/trivial-storage.md" "no new storage"
write_trivial trivial-unit 'trivial: no new storage, no behaviour move: fixes the rounding of one displayed total'
expect_verdict fail "trivial without \"no new unit\" fails" "$work_dir/trivial-unit.md" "no new unit"
write_trivial trivial-move 'trivial: no new storage, no new unit: fixes the rounding of one displayed total'
expect_verdict fail "trivial without \"no behaviour move\" fails" "$work_dir/trivial-move.md" "no behaviour move"
write_trivial trivial-reason 'trivial: no new storage, no new unit, no behaviour move: typo'
expect_verdict fail "trivial with no reason fails" "$work_dir/trivial-reason.md" "give the reason"
printf 'a note first\ntrivial: no new storage, no new unit, no behaviour move: fixes a total\n%s\n%s\n' "$trivial_tail" "$trivial_plan" > "$work_dir/trivial-late.md"
expect_verdict fail "a trivial line that is not first fails" "$work_dir/trivial-late.md" "§SH1: missing"
printf 'trivial: no new storage, no new unit, no behaviour move: fixes the rounding of one displayed total\n' > "$work_dir/trivial-bare.md"
expect_verdict fail "trivial with no Existing line fails" "$work_dir/trivial-bare.md" "also answer \"existing:"
expect_verdict fail "trivial with no Scope line fails" "$work_dir/trivial-bare.md" "also answer \"scope:"
sed 's/ => 0 hits/ => 3 hits/' "$work_dir/trivial.md" > "$work_dir/trivial-lie.md"
expect_verdict fail "trivial whose Existing search gives another count fails" "$work_dir/trivial-lie.md" "gives 0 hits, not the 3 claimed"
sed 's/^scope:.*/scope: n\/a/' "$work_dir/trivial.md" > "$work_dir/trivial-na.md"
expect_verdict fail "trivial with a bare n/a for Scope fails" "$work_dir/trivial-na.md" "a bare n/a is not evidence"

# Evidence on each dimension line.
make_variant no-evidence '/§SH6 /s/ \| evidence: .*$//'
expect_verdict fail "a dimension line with no evidence fails" "$work_dir/no-evidence.md" "§SH6: no \"| evidence:"
make_variant wrong-label 's/§SH3 ownership:/§SH3 owners:/'
expect_verdict fail "a changed dimension label fails" "$work_dir/wrong-label.md" "§SH3: the box is \"owners\", it grades \"ownership\""
make_variant bare-na '/§SH9 /s/n\/a: no new query or loop/n\/a/'
expect_verdict fail "a bare n/a fails" "$work_dir/bare-na.md" "§SH9: a bare n/a is not evidence"
make_variant short-na '/§SH9 /s/n\/a: no new query or loop/n\/a: none/'
expect_verdict fail "an n/a with a one-word reason fails" "$work_dir/short-na.md" "§SH9: n/a needs a reason of 3 or more words"
make_variant no-number '/§SH12 /s/evidence: .*/evidence: plenty/'
expect_verdict fail "evidence that is no search, location or number fails" "$work_dir/no-number.md" "§SH12: evidence is a search"
make_variant bad-search '/§SH2 /s/evidence: .*/evidence: search: grep -rn fulfilment_mode app/'
expect_verdict fail "a search with no hit count fails" "$work_dir/bad-search.md" "§SH2: a search reads"

# The Existing search is run again from the root.
make_variant lying-count 's/ => 0 hits/ => 4 hits/'
expect_verdict fail "an Existing search claiming 4 hits where there are 0 fails" "$work_dir/lying-count.md" "run again from the repo root, the search gives 0 hits, not the 4 claimed"
mkdir -p "$work_dir/repo-with-hits/app"
printf 'fulfilment_mode = :pickup\n' > "$work_dir/repo-with-hits/app/order.rb"
saved_root=$root_dir
root_dir="$work_dir/repo-with-hits"
expect_verdict fail "an Existing search claiming 0 hits where the repo has 1 fails" "$work_dir/passing.md" "the search gives 1 hits, not the 0 claimed"
make_variant true-count 's/ => 0 hits/ => 1 hits/'
expect_verdict pass "an Existing search whose count matches passes" "$work_dir/true-count.md"
root_dir=$saved_root
make_variant writing-search 's/grep -rn "fulfilment_mode" app => 0 hits/rm -rf app => 0 hits/'
expect_verdict fail "an Existing search that is not read-only fails" "$work_dir/writing-search.md" "the search is not read-only"
make_variant chained-search 's/grep -rn "fulfilment_mode" app => 0 hits/grep -rn x app; touch created => 0 hits/'
expect_verdict fail "an Existing search chained with ; fails" "$work_dir/chained-search.md" "the search is not read-only"
make_variant redirect-search 's/grep -rn "fulfilment_mode" app => 0 hits/grep -rn x app > created => 0 hits/'
expect_verdict fail "an Existing search with a redirect fails" "$work_dir/redirect-search.md" "the search is not read-only"
make_variant piped-search 's/grep -rn "fulfilment_mode" app => 0 hits/grep -rn x app | wc -l => 1 hits/'
expect_verdict pass "an Existing search piped through read-only programs passes" "$work_dir/piped-search.md"
if [ ! -e "$root_dir/created" ] && [ ! -e "$work_dir/created" ]; then echo "ok   no search wrote a file"; passes=$((passes + 1)); else echo "FAIL a search wrote a file"; failures=$((failures + 1)); fi


# Each way a search can write a file or run a program is refused; a quoted | or => is text, not a pipe or redirect.
# make_search_variant <name> <command>: the passing file with its Existing search replaced.
make_search_variant() {
  local template_text
  template_text=$(cat "$work_dir/passing.md")
  printf '%s\n' "${template_text/grep -rn \"fulfilment_mode\" app => 0 hits/$2 => 0 hits}" > "$work_dir/$1.md"
}
make_search_variant search-background 'grep -rn x app & touch created'
expect_verdict fail "an Existing search with background is refused" "$work_dir/search-background.md" "the search is not read-only"
make_search_variant search-input-redirect 'grep -rn x < app'
expect_verdict fail "an Existing search with input redirect is refused" "$work_dir/search-input-redirect.md" "the search is not read-only"
# shellcheck disable=SC2016 # the backtick and $( are the text under test
make_search_variant search-backtick 'grep -rn `id` app'
expect_verdict fail "an Existing search with backtick is refused" "$work_dir/search-backtick.md" "the search is not read-only"
# shellcheck disable=SC2016
make_search_variant search-substitution 'grep -rn $(id) app'
expect_verdict fail "an Existing search with substitution is refused" "$work_dir/search-substitution.md" "the search is not read-only"
make_search_variant search-find-exec 'find . -exec rm {} +'
expect_verdict fail "an Existing search with find exec is refused" "$work_dir/search-find-exec.md" "the search is not read-only"
make_search_variant search-find-delete 'find . -name x -delete'
expect_verdict fail "an Existing search with find delete is refused" "$work_dir/search-find-delete.md" "the search is not read-only"
make_search_variant search-find-fprint 'find . -fprint out.txt'
expect_verdict fail "an Existing search with find fprint is refused" "$work_dir/search-find-fprint.md" "the search is not read-only"
make_search_variant search-find-fls 'find . -fls out.txt'
expect_verdict fail "an Existing search with find fls is refused" "$work_dir/search-find-fls.md" "the search is not read-only"
make_search_variant search-git-push 'git push origin main'
expect_verdict fail "an Existing search with git push is refused" "$work_dir/search-git-push.md" "the search is not read-only"
make_search_variant search-git-output 'git diff --output=o.txt'
expect_verdict fail "an Existing search with git output is refused" "$work_dir/search-git-output.md" "the search is not read-only"
make_search_variant search-sort-output 'grep -rn x app | sort -o out.txt'
expect_verdict fail "an Existing search with sort output is refused" "$work_dir/search-sort-output.md" "the search is not read-only"
make_search_variant search-rg-pre 'rg --pre ./x foo src'
expect_verdict fail "an Existing search with rg pre is refused" "$work_dir/search-rg-pre.md" "the search is not read-only"
make_search_variant search-uniq-output 'grep -rn x app | uniq in out'
expect_verdict fail "an Existing search with uniq output is refused" "$work_dir/search-uniq-output.md" "the search is not read-only"
make_search_variant search-tail-follow 'tail -f log.txt'
expect_verdict fail "an Existing search with tail follow is refused" "$work_dir/search-tail-follow.md" "the search is not read-only"
make_search_variant search-sort-attached-output 'grep -rn x app | sort -oout.txt'
expect_verdict fail "an Existing search with sort -oFILE attached is refused" "$work_dir/search-sort-attached-output.md" "the search is not read-only"
make_search_variant search-sort-cluster-output 'sort -ox app'
expect_verdict fail "an Existing search with sort -ox in a cluster is refused" "$work_dir/search-sort-cluster-output.md" "the search is not read-only"
make_search_variant search-sort-long-output 'sort --output out.txt app'
expect_verdict fail "an Existing search with sort --output FILE is refused" "$work_dir/search-sort-long-output.md" "the search is not read-only"
make_search_variant search-sort-compress 'sort --compress-program=sh app'
expect_verdict fail "an Existing search with sort --compress-program is refused" "$work_dir/search-sort-compress.md" "the search is not read-only"
make_search_variant search-git-grep-pager 'git grep -Oless x'
expect_verdict fail "an Existing search with git grep -Oless is refused" "$work_dir/search-git-grep-pager.md" "the search is not read-only"
make_search_variant search-git-diff-output-file 'git diff --output o.txt'
expect_verdict fail "an Existing search with git diff --output FILE is refused" "$work_dir/search-git-diff-output-file.md" "the search is not read-only"
make_search_variant search-unlisted-flag 'rg --hostname-bin ./x foo src'
expect_verdict fail "an Existing search with a flag not on the allowlist is refused" "$work_dir/search-unlisted-flag.md" "the search is not read-only"
make_search_variant search-quoted-dashes-sort 'sort "a -- b" -o out app'
expect_verdict fail "a -- inside quotes does not end the options: sort -o after it is refused" "$work_dir/search-quoted-dashes-sort.md" "the search is not read-only"
make_search_variant search-quoted-dashes-rg 'rg "x -- y" --pre z src'
expect_verdict fail "a -- inside quotes does not end the options: rg --pre after it is refused" "$work_dir/search-quoted-dashes-rg.md" "the search is not read-only"
make_search_variant search-quoted-flag-text 'rg -n "x -y --z" src'
expect_verdict pass "flag-looking words inside a quoted pattern are text" "$work_dir/search-quoted-flag-text.md"
make_search_variant search-rg-json 'rg --json --stats -M 100 foo src'
expect_verdict pass "rg --json, --stats and -M with a value pass" "$work_dir/search-rg-json.md"
make_search_variant search-rev-parse 'git rev-parse --abbrev-ref HEAD'
expect_verdict pass "git rev-parse with listed flags passes" "$work_dir/search-rev-parse.md"
make_search_variant search-rev-parse-unlisted 'git rev-parse --git-path x'
expect_verdict fail "git rev-parse with an unlisted flag is refused" "$work_dir/search-rev-parse-unlisted.md" "the search is not read-only"
make_search_variant search-grouped-flags 'rg -inC3 -e foo --glob "*.rb" src'
expect_verdict pass "grouped short flags, an attached value and a flag value in the next word pass" "$work_dir/search-grouped-flags.md"
make_search_variant search-spaced-value 'grep -rn -C 3 x app | sort -u | head -n 5'
expect_verdict pass "a short flag value in the next word passes" "$work_dir/search-spaced-value.md"
make_search_variant search-git-log 'git log --oneline -5 --author x -- src'
expect_verdict pass "git log with listed flags passes" "$work_dir/search-git-log.md"
make_search_variant search-find-listed 'find . -name x -type f -maxdepth 2'
expect_verdict pass "find with listed flags passes" "$work_dir/search-find-listed.md"
make_search_variant search-quoted-pipe 'rg -n "a|b" src'
expect_verdict pass "a | inside quotes is part of the pattern, not a pipe" "$work_dir/search-quoted-pipe.md"
make_search_variant search-quoted-arrow 'rg -n "=>" src'
expect_verdict pass "a => inside quotes is part of the pattern, not a redirect" "$work_dir/search-quoted-arrow.md"
make_variant zero-line '/§SH7 /s/evidence: .*/evidence: app\/models\/order.rb:0/'
mkdir -p "$root_dir/app/models"
printf 'class Order\nend\n' > "$root_dir/app/models/order.rb"
expect_verdict fail "a cited line 0 is refused" "$work_dir/zero-line.md" "cites a line the file does not have"
rm -rf "$root_dir/app"

# A cited path:line must exist.
make_variant missing-location '/§SH7 /s/evidence: .*/evidence: app\/models\/order.rb:12/'
expect_verdict fail "a cited file that does not exist fails" "$work_dir/missing-location.md" "§SH7: app/models/order.rb:12 cites a file that does not exist"
mkdir -p "$root_dir/app/models"
printf 'class Order\nend\n' > "$root_dir/app/models/order.rb"
expect_verdict fail "a cited line the file does not have fails" "$work_dir/missing-location.md" "cites a line the file does not have"
make_variant real-location '/§SH7 /s/evidence: .*/evidence: app\/models\/order.rb:2/'
expect_verdict pass "a cited path:line that exists passes" "$work_dir/real-location.md"
rm -rf "$root_dir/app"

# The 16 dimension names.
names=$(bash "$checker" --dimensions)
expect_count=$(printf '%s\n' "$names" | wc -l | tr -d ' ')
if [ "$expect_count" = 16 ] && [ "$(printf '%s\n' "$names" | head -n 1)" = need ] && [ "$(printf '%s\n' "$names" | tail -n 1)" = scope ]; then
  echo "ok   --dimensions prints the 16 names, need first and scope last"; passes=$((passes + 1))
else
  echo "FAIL --dimensions printed: $names"; failures=$((failures + 1))
fi

# Review findings (step 9): two for one unit reopen the shape.
printf 'checkout form\tlabel missing\ncheckout form\ttotal wrong\nreport\tone only\n' > "$work_dir/findings.tsv"
checker_args=(--findings "$work_dir/findings.tsv")
expect_verdict fail "two findings for one unit with no reopened line fail" "$work_dir/passing.md" "1 unit(s) have two or more review findings"
{ cat "$work_dir/passing.md"; printf -- '- reopened: label missing and total wrong | the form no longer computes the total, the order model does | approval: "yes, move the total to the model"\n'; } > "$work_dir/reopened.md"
expect_verdict pass "a reopened line with the person's words passes" "$work_dir/reopened.md"
{ cat "$work_dir/passing.md"; printf -- '- reopened: label missing and total wrong | the order model computes the total | approval: ok\n'; } > "$work_dir/reopened-bad.md"
expect_verdict fail "a reopened line with no quoted approval fails" "$work_dir/reopened-bad.md" "1 unit(s) have two or more review findings"
expect_verdict fail "a trivial declaration with stacked findings fails" "$work_dir/trivial.md" "so the change is not trivial"
printf 'checkout form\tlabel missing\nreport\tone only\n' > "$work_dir/findings-one.tsv"
checker_args=(--findings "$work_dir/findings-one.tsv")
expect_verdict pass "one finding per unit needs no reopened line" "$work_dir/passing.md"
expect_verdict pass "one finding per unit leaves a trivial declaration alone" "$work_dir/trivial.md"
checker_args=()

# --- L13: the wheel line, what already does the whole job, comes before any shape -----------------------------------
grep -v '^- wheel:' "$work_dir/passing.md" > "$work_dir/no-wheel.md"
expect_verdict fail "L13 a shape with no wheel line fails" "$work_dir/no-wheel.md" "wheel: no"
make_variant wheel-code 's/^- wheel: [^|]*\|/- wheel: adds fulfilmentMode to order.rb and reads it from OrderForm |/'
expect_verdict fail "L13 a wheel job with code identifiers fails" "$work_dir/wheel-code.md" "plain words"
make_variant wheel-short 's/^- wheel: [^|]*\|/- wheel: adds a mode |/'
expect_verdict fail "L13 a wheel job under five words fails" "$work_dir/wheel-short.md" "five or more words"
make_variant wheel-no-count 's/searched: [^|]*\|/searched: routes and libraries |/'
expect_verdict fail "L13 a wheel with no search count fails" "$work_dir/wheel-no-count.md" "wheel: the line reads"
make_variant wheel-stock 's/verdict: .*$/verdict: none/'
expect_verdict fail "L13 a wheel with a one-word verdict fails" "$work_dir/wheel-stock.md" "wheel: the line reads"
expect_verdict pass "L13 a trivial declaration needs no wheel line" "$work_dir/trivial.md"
expect_contains_in_skill() { if grep -qF -- "$2" "$skill"; then echo "ok   $1"; passes=$((passes + 1)); else echo "FAIL $1"; failures=$((failures + 1)); fi; }
expect_contains_in_skill "L13 the skill's step 3 asks what already does the whole job, before any shape" "ask what already does the whole job"

bash "$checker" >/dev/null 2>&1
if [ $? -eq 2 ]; then echo "ok   no argument is a usage error"; passes=$((passes + 1)); else echo "FAIL no argument should exit 2"; failures=$((failures + 1)); fi
bash "$checker" "$work_dir/absent.md" >/dev/null 2>&1
if [ $? -eq 2 ]; then echo "ok   an unreadable file is a usage error"; passes=$((passes + 1)); else echo "FAIL unreadable file should exit 2"; failures=$((failures + 1)); fi

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

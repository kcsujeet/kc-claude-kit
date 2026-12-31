#!/usr/bin/env bash
# Tests the try-out's two scripts, skills/test/scripts/list-uses.sh and check-tried.sh, with the lists they share with the
# pull request block (scripts/changed-code-files.sh): the rows name what a change touches, and none is left unanswered.
# shellcheck disable=SC2016 # the backticks and dollar signs are part of the text
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
list=$plugin_dir/skills/test/scripts/list-uses.sh
tried=$plugin_dir/skills/test/scripts/check-tried.sh
work_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

# put <path> <line>...: writes a file of the repo, a line for each word after the path.
put() { mkdir -p "$(dirname "$1")"; local path=$1; shift; printf '%s\n' "$@" > "$path"; }

repo=$work_dir/shop
git init -q -b main "$repo"
cd "$repo"
git config user.name t
git config user.email t@example.test
put packages/ui/package.json '{ "name": "@shop/ui", "exports": { "./*": "./src/parts/*/index.ts" } }'
put packages/ui/src/parts/Field/index.ts "export { Field } from './Field'"
put packages/ui/src/parts/Field/Field.tsx 'export const Field = () => null'
put apps/web/package.json '{ "name": "web", "imports": { "#lib/*": "./lib/*.ts" } }'
put apps/web/src/OrderForm.tsx "import { Field } from '@shop/ui/Field'"
put apps/web/src/Cart.tsx "import { getTotal } from './total'"
put apps/web/src/Summary.tsx "import { getTotal } from '@/total'"
put apps/web/src/Badge.tsx "const total = await import('./total')"
put apps/web/src/total.test.ts "import { getTotal } from './total'"
put apps/web/src/total.stories.tsx "import { getTotal } from './total'"
put apps/web/src/Other.tsx "import { x } from 'total'"
put apps/web/src/total.ts 'export const getTotal = 1'
put apps/web/lib/money.ts 'export const format = 1'
put apps/web/src/Price.tsx "import { format } from '#lib/money'"
put app/models/order.rb 'module Shop' '  class Order' '  end' 'end'
put app/jobs/refund_job.rb 'class RefundJob' '  def perform = Shop::Order.new' 'end'
put app/views/orders.erb '<%= Order.count %>'
put app/models/unrelated.rb 'module Shop' 'end'
put bin/ship.sh 'echo ship'
put bin/release.sh 'bash "$(dirname "$0")/ship.sh"'
put app/lib/taxes.rb 'module Shop' '  module Taxes' '  end' 'end'
put app/lib/bill.rb 'Shop::Taxes.add' 
put app/lib/gone.rb 'class Gone' 'end'
git add -A
git commit -qm base
git checkout -qb work
put packages/ui/src/parts/Field/Field.tsx 'export const Field = () => 1'
put apps/web/src/total.ts 'export const getTotal = 2'
put apps/web/lib/money.ts 'export const format = 2'
put app/models/order.rb 'module Shop' '  class Order' '    def total = 1' '  end' 'end'
put bin/ship.sh 'echo shipped'
put app/lib/taxes.rb 'module Shop' '  module Taxes' '    RATE = 1' '  end' 'end'
git rm -q app/lib/gone.rb
git commit -qam change
put apps/web/src/New.tsx 'export const New = () => null'
put apps/web/src/order.types.ts 'export type Order = { id: string }'
put apps/web/src/shapes.ts "export type Shape = 'a'" 'export const shapes = []'
put apps/web/src/env.d.ts 'declare const x: number'
put apps/web/next.config.ts 'export default {}'
put apps/web/src/more.test.ts 'it()'
put apps/web/src/README.md 'notes'

bash "$list" main --out "$work_dir/rows" > "$work_dir/said"
rows=$(sed 1d "$work_dir/rows")
expect_eq "the first line holds the commit and branch" "$(printf 'head %s\twork' "$(git rev-parse HEAD)")" "$(head -1 "$work_dir/rows")"
expect_eq "each changed code file, with what uses it" 'app/lib/taxes.rb
  uses it: app/lib/bill.rb
app/models/order.rb
  uses it: app/jobs/refund_job.rb
  uses it: app/views/orders.erb
apps/web/lib/money.ts
  uses it: apps/web/src/Price.tsx
apps/web/src/New.tsx
apps/web/src/shapes.ts
apps/web/src/total.ts
  uses it: apps/web/src/Badge.tsx
  uses it: apps/web/src/Cart.tsx
  uses it: apps/web/src/Summary.tsx
bin/ship.sh
  uses it: bin/release.sh
packages/ui/src/parts/Field/Field.tsx
  uses it: apps/web/src/OrderForm.tsx' "$(sed -E 's/^\[[0-9]+\] //' <<< "$rows")"
expect_eq "rows are numbered in turn" "$(seq 17 | paste -sd' ' -)" "$(sed -E 's/^\[([0-9]+)\].*/\1/' <<< "$rows" | paste -sd' ' -)"
expect_contains "it says how many" "17 rows to try" "$(cat "$work_dir/said")"
status=0; bash "$list" main > /dev/null 2>&1 || status=$?
expect_eq "no file to write is a usage error" 2 "$status"

# The rounds and the report stand under the list; a test about them sets its own.
run_tried() {
  grep -qiE '^(- )?round' "$work_dir/rows" || printf '%s\n' "${rounds-round 1: 0 found: by hand
report: https://reports.example.test/1
way back: the new-price setting}" >> "$work_dir/rows"
  local output status=0; output=$(bash "$tried" "$work_dir/rows" 2>&1) || status=$?; printf '%s\nstatus %s' "$output" "$status"
}
record=$repo/.git/kc-dev/tried
is_recorded() { [ -e "$record" ] && echo yes || echo no; }
answers=$work_dir/rows.answers
output=$(run_tried)
expect_contains "a row with no answer is named" "row 17 has no answer:   uses it: apps/web/src/OrderForm.tsx" "$output"
expect_contains "and it fails" "status 1" "$output"
printf '1-10 tried: opened each\n11-16 tried: saved, read it again\n' > "$answers"
expect_contains "one left is still left" "16 tried, 0 not tried" "$(run_tried)"
expect_eq "nothing is recorded meanwhile" no "$(is_recorded)"
echo '17 tried:' >> "$answers"
expect_contains "an empty answer is refused" "says nothing" "$(run_tried)"
printf '1-10 tried: ok\n17 nope\n' > "$answers"
expect_contains "a line it cannot read is named" 'cannot read "17 nope"' "$(run_tried)"
printf '1-10 tried: ok\n18 tried: fine\n' > "$answers"
expect_contains "a number that is no row is named" "there is no row 18" "$(run_tried)"
printf '1-11 tried: all of them\n12-17 tried: the rest\n' > "$answers"
expect_contains "one answer does not cover 11 rows" "answers 11 rows" "$(run_tried)"
printf '1-10 tried: opened\n11-17 tried: opened\n' > "$answers"
expect_contains "the same words do not answer twice" '"opened" answers two lines' "$(run_tried)"
printf '1,3, 5-12 tried: opened each\n13-16 tried: saved\n2 not tried: needs a card terminal\n4 tried: read it\n17 tried: sent it\n' > "$answers"
output=$(run_tried)
expect_contains "what was not tried is shown" '16 tried, 1 not tried
not tried: 2   uses it: app/lib/bill.rb: needs a card terminal
nothing is recorded' "$output"
expect_contains "and it fails" "status 1" "$output"
expect_eq "with a row not tried nothing is recorded" no "$(is_recorded)"
sed -i.bak 's/^2 not tried.*/2 tried: added an order/' "$answers"
expect_contains "a complete list passes" "status 0" "$(run_tried)"
changed='app/lib/taxes.rb
app/models/order.rb
apps/web/lib/money.ts
apps/web/src/New.tsx
apps/web/src/shapes.ts
apps/web/src/total.ts
bin/ship.sh
packages/ui/src/parts/Field/Field.tsx'
expect_eq "each changed file is recorded" "$(while read -r path; do printf '%s\twork\t%s\n' "$(git rev-parse HEAD)" "$path"; done <<< "$changed")" "$(cat "$record")"
sed -i.bak "s/^head [0-9a-f]*/head 0000000000000000000000000000000000000000/" "$work_dir/rows"
output=$(run_tried)
expect_contains "a commit the repo does not have is not recorded" "does not have commit" "$output"
expect_contains "and it fails" "status 1" "$output"
sed -i.bak "s/^head 0*/head $(git rev-parse HEAD)/" "$work_dir/rows"
rm "$answers"
printf '1-10 tried: under the list\n11-17 tried: and the rest\n' >> "$work_dir/rows"
expect_contains "answers under the list count" "17 tried, 0 not tried" "$(run_tried)"

# try_rounds <line>...: the list with only these rounds under it.
try_rounds() { sed -i.bak -E '/^(- )?(round|report|way back)/Id' "$work_dir/rows"; rounds=$(printf '%s\n' "$@") run_tried; }
expect_contains "no round at all is refused" "no round is written down" "$(try_rounds '')"
expect_contains "a last round that found something is refused" "round 1 found 14; go again in a different way" "$(try_rounds 'round 1: 14 found: by hand')"
expect_contains "one more that finds nothing passes" "status 0" "$(try_rounds 'round 1: 14 found: by hand' 'round 2: 0 found: random keys')"
expect_contains "the same way twice is refused" "round 2 was done as another round was" "$(try_rounds 'round 1: 14 found: By hand' 'round 2: 0 found: by hand')"
expect_contains "a round with no way is refused" "round 1 says nothing of how" "$(try_rounds 'round 1: 0 found:')"
expect_contains "a round left out is named" "round 3 comes after round 1" "$(try_rounds 'round 1: 2 found: by hand' 'round 3: 0 found: random keys')"
expect_contains "a full stop does not make it another way" "round 2 was done as another round was" "$(try_rounds 'round 1: 14 found: by hand' 'round 2: 0 found: by hand.')"
expect_contains "a capital and a bullet are read" "status 0" "$(try_rounds '- Round 1: 0 found: by hand')"
expect_contains "a round with no number is told how to say it" 'write "round 1: 3 found' "$(try_rounds 'round 1: none found: by hand')"
echo 'round 1: 0 found: by hand' > "$answers"
expect_contains "rounds in the answers file count" "status 0" "$(try_rounds '')"
rm "$answers"
expect_contains "a list with nothing to compare needs no report" "status 0" "$(try_rounds 'round 1: 0 found: by hand')"

cp "$work_dir/rows" "$work_dir/rows.kept"
head -1 "$work_dir/rows.kept" > "$work_dir/rows"
expect_eq "a list with nothing to try needs no round" "" "$(rounds='' run_tried | grep 'no round' || true)"
mv "$work_dir/rows.kept" "$work_dir/rows"

# What counts as code, here and in the pull request block.
codes=$plugin_dir/scripts/changed-code-files.sh
kinds=$work_dir/kinds
git init -q -b main "$kinds"
cd "$kinds"
git config user.name t
git config user.email t@example.test
put gone.rb 'class Gone' 'end'
put gone.types.ts 'export type Gone = string'
git add -A
git commit -qm base
git rm -q gone.rb gone.types.ts
for path in a.rake a.erb a.jbuilder a.arb a.haml a.slim a.css a.scss 'we"ird.ts' 'sp ace é.ts'; do put "$path" 'const x = 1'; done
put abstract.ts 'type P = { id: string }' 'export abstract class B { run() {} }'
put memo.tsx 'type P = { id: string }' 'export default memo((p: P) => null)'
put shape.ts 'export default interface Shape {}'
put notes.md 'notes'
expect_eq "templates, styles, tasks, odd names and code beside a type" 'a.arb a.css a.erb a.haml a.jbuilder a.rake a.scss a.slim abstract.ts memo.tsx sp ace é.ts we"ird.ts' "$(bash "$codes" HEAD | paste -sd' ' -)"
expect_contains "a review reads deleted code too" "gone.rb" "$(bash "$codes" --deleted HEAD)"
expect_eq "but not a deleted file of types" "" "$(bash "$codes" --deleted HEAD | grep types || true)"
git add -A
git commit -qm all
expect_eq "between two commits the text is the commit's" "a.arb a.css a.erb a.haml a.jbuilder a.rake a.scss a.slim abstract.ts memo.tsx sp ace é.ts we\"ird.ts" "$(bash "$codes" HEAD~1 HEAD | paste -sd' ' -)"
put shape.ts 'export default interface Shape {}' 'export const added = 1'
expect_eq "between two commits an uncommitted line does not count" "a.arb a.css a.erb a.haml a.jbuilder a.rake a.scss a.slim abstract.ts memo.tsx sp ace é.ts we\"ird.ts" "$(bash "$codes" HEAD~1 HEAD | paste -sd' ' -)"
git checkout -q shape.ts
put notes.md 'more notes'
status=0; output=$(bash "$codes" HEAD) || status=$?
expect_eq "a change of documents alone lists nothing and passes" "0 " "$status $output"
status=0; bash "$list" HEAD --out "$work_dir/docs-rows" > /dev/null || status=$?
expect_eq "its try-out list has no rows" "0 1" "$status $(grep -c '' "$work_dir/docs-rows")"
mkdir many
for number in $(seq 1500); do echo "export const n$number = 1" > "many/$number.ts"; done
started=$SECONDS
expect_eq "1,500 new files are all listed" 1500 "$(bash "$codes" HEAD | grep -c .)"
expect_eq "in under 3 seconds" yes "$([ $((SECONDS - started)) -lt 3 ] && echo yes || echo "no: $((SECONDS - started))")"

# A user reached by a built file's name, or by a path of tsconfig.json.
alias=$work_dir/alias
git init -q -b main "$alias"
cd "$alias"
git config user.name t
git config user.email t@example.test
put tsconfig.json '{ "compilerOptions": { "baseUrl": ".", "paths": { "@ui/*": ["widgets/*"] } } }'
put widgets/Button.ts 'export const Button = 1'
put src/total.ts 'export const total = 1'
put src/Cart.ts "import { total } from './total.js'"
put src/Page.ts "import { Button } from '@ui/Button'"
git add -A
git commit -qm base
put widgets/Button.ts 'export const Button = 2'
put src/total.ts 'export const total = 2'
bash "$list" HEAD --out "$work_dir/alias-rows" > /dev/null
expect_eq "both users are listed" 'src/total.ts
  uses it: src/Cart.ts
widgets/Button.ts
  uses it: src/Page.ts' "$(sed 1d "$work_dir/alias-rows" | sed -E 's/^\[[0-9]+\] //')"

# A new version kept beside the old one is compared with it, and each difference is explained.
versions=$work_dir/versions
git init -q -b main "$versions"
cd "$versions"
git config user.name t
git config user.email t@example.test
put src/Field.tsx 'export const Field = 1'
put src/order-list.ts 'export const orders = 1'
put src/letter.ts 'export const letter = 1'
git add -A
git commit -qm base
put src/next/Field.tsx 'export const Field = 2'
put src/new-order-list.ts 'export const orders = 2'
put src/newsletter.ts 'export const newsletter = 1'
bash "$list" HEAD --out "$work_dir/rows" > /dev/null
expect_eq "each new version has a row to compare it" 'src/new-order-list.ts
  compare with the other version: src/order-list.ts
src/newsletter.ts
src/next/Field.tsx
  compare with the other version: src/Field.tsx' "$(sed 1d "$work_dir/rows" | sed -E 's/^\[[0-9]+\] //')"
answers=$work_dir/rows.answers
report=$work_dir/report.txt
printf '1,3,4 tried: opened each\n2 tried: looked at both\n5 tried: %s\n' "$report" > "$answers"
commit=$(git rev-parse HEAD)
printf 'compared 1 flows at 2 sizes, 3 steps, 4 elements watched: 2 differences\ncommit %s, old a, new b\nD1 checkout: width 200 -> 100\nD2 checkout: cursor pointer -> text\n' "$commit" > "$report"
output=$(run_tried)
expect_contains "a comparison with no report is refused" "row 2 compares two versions: name the report.txt" "$output"
expect_contains "a difference with no reason is named" "row 5: D2 is not explained: checkout: cursor" "$output"
printf 'D1 ok: agreed narrower\nD2 ok:\n' > "$report.answers"
output=$(run_tried)
expect_contains "an empty reason does not count" "D2 is not explained" "$output"
expect_eq "an explained one is not named" "" "$(grep 'D1' <<< "$output" || true)"
printf 'D1 ok: agreed narrower\nD2 ok: the old one was wrong\n' > "$report.answers"
printf '1,3,4 tried: opened each\n2 tried: gave both: 3 orders, the same list\n5 tried: %s\n' "$report" > "$answers"
expect_contains "with every difference explained it passes" "status 0" "$(run_tried)"
expect_contains "a replacement needs a report people can read" "a part replaces another" "$(try_rounds 'round 1: 0 found: by hand')"
expect_contains "an empty link is none" "a part replaces another" "$(try_rounds 'round 1: 0 found: by hand' 'report: soon' 'way back: a setting')"
expect_contains "a small one can stand in the pull request" "status 0" "$(try_rounds 'round 1: 0 found: by hand' 'report: in the pull request: one function' 'way back: revert it, only one page uses it')"
expect_contains "a capital and a bullet are read there too" "status 0" "$(try_rounds 'round 1: 0 found: by hand' '- Report: https://reports.example.test/1' '- Way back: a setting')"
expect_contains "a dash is no way back" 'add "way back:' "$(try_rounds 'round 1: 0 found: by hand' 'report: https://reports.example.test/1' 'way back: -')"
expect_contains "with no way back it is refused" 'add "way back:' "$(try_rounds 'round 1: 0 found: by hand' 'report: https://reports.example.test/1')"
printf '1,3,4 tried: opened each\n2 tried: not a version of it: lists other things\n5 tried: gave both: a name\n' > "$answers"
output=$(run_tried)
expect_contains "a screen needs the report" "row 5 compares two versions" "$output"
expect_eq "names alike by chance are passed over" "" "$(grep 'row 2' <<< "$output" || true)"
mkdir "$work_dir/second run"
sed 's/ 4 elements/ 0 elements/' "$report" > "$work_dir/second run/report.txt"
printf '1,3,4 tried: opened each\n2 tried: not a version of it: lists other things\n5 tried: not a version of it: only a like name\n' > "$answers"
expect_eq "with no replacement among them no report is asked" "" "$(try_rounds 'round 1: 0 found: by hand' | grep 'a part replaces' || true)"
printf '1,3,4 tried: opened each\n2 tried: gave both: 3 orders\n5 tried: the report.txt files "%s" and %s\n' "$report" "$work_dir/second run/report.txt" > "$answers"
output=$(run_tried)
expect_contains "each report named is read, a space in its path too" "second run/report.txt watched nothing" "$output"
expect_contains "with its own differences" "D1 is not explained" "$output"
sed "s/$commit/abc123/" "$report" > "$work_dir/second run/report.txt"
expect_contains "a report of another commit is refused" "is of commit abc123" "$(run_tried)"
put src/NewField.tsx 'export const Field = 3'
put app/orders/page.tsx 'export default 1'
put app/orders/new/page.tsx 'export default 2'
put app/orders/+page.svelte 'a'
put app/orders/new/+page.svelte 'b'
bash "$list" HEAD --out "$work_dir/rows" > /dev/null
expect_eq "two new versions are each compared with the old one, and an address is no version" '  compare with the other version: src/order-list.ts
  compare with the other version: src/Field.tsx
  compare with the other version: src/Field.tsx' "$(grep 'compare with' "$work_dir/rows" | sed -E 's/^\[[0-9]+\] //' | sort -r)"

# A change too large for the environment still lists.
long=$(printf 'n%.0s' $(seq 200))
for number in $(seq 1000 6999); do put "src/$long-$number.ts" 'export const n = 1'; done
if bash "$list" HEAD --out "$work_dir/large-rows" > /dev/null 2>&1; then listed=$(grep -c "^\[[0-9]*\] src/$long" "$work_dir/large-rows"); else listed="did not run"; fi
expect_eq "6,000 changed files are listed" 6000 "$listed"

exit "$failures"

#!/usr/bin/env bash
# Tests skills/plan/scripts/list-past-tries.sh against a small repo and a stand-in for gh: an approach that was dropped shows,
# in a pull request closed without a merge and in the commits a squash hid, and what the list may lack is said.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
script=$(dirname "$tests_dir")/skills/plan/scripts/list-past-tries.sh
work_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

mkdir -p "$work_dir/bin" "$work_dir/shop/src"
cat > "$work_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
if [ -n "${GH_DOWN:-}" ] && [[ "$*" == *$GH_DOWN* ]]; then echo "no network" >&2; exit 1; fi
commit() { printf '{"sha":"%s","commit":{"author":{"date":"2024-01-01T00:00:00Z"},"message":"%s"}}' "$1" "$2"; }
pull() { printf '{"number":%s,"state":"%s","closedAt":"%s","title":"%s"' "$1" "$2" "$3" "$4"; }
filter='' input=''
case "$*" in
  *is:unmerged*) input="[$(pull 7 CLOSED 2024-02-01T00:00:00Z 'Receipt as data'),\"changedFiles\":2,\"files\":[{\"path\":\"src/receipt.ts\"},{\"path\":\"src/other.ts\"}]},$(pull 8 CLOSED 2024-02-02T00:00:00Z Colours),\"changedFiles\":101,\"files\":[{\"path\":\"src/receipt.ts.md\"}]},$(pull 6 CLOSED 2024-01-02T00:00:00Z 'Ticket as text'),\"changedFiles\":1,\"files\":[{\"path\":\"src/ticket.ts\"}]},$(pull 10 CLOSED 2024-01-03T00:00:00Z Beans),\"changedFiles\":1,\"files\":[{\"path\":\"src/café.ts\"}]}]" ;;
  *"pr list -R shop/api"*) input="[$(pull 7 MERGED 2024-05-01T00:00:00Z 'Receipt on the server')}]" ;;
  *"--search nothing"*) input='[]' ;;
  *"--search till"*) input="[$(pull 12 OPEN '' 'Till roll')}]" ;;
  *"--search many"*) input="[$(for number in $(seq 1001 1100); do pull "$number" MERGED 2024-01-01T00:00:00Z Many; printf '},'; done)$(pull 1101 MERGED 2024-01-01T00:00:00Z Many)}]"; input=$(jq -c '.[:100]' <<< "$input") ;;
  *"pr list"*) input="[$(pull 9 MERGED 2024-03-01T00:00:00Z 'Receipt picture')},$(pull 7 CLOSED 2024-02-01T00:00:00Z 'Receipt as data')}]" ;;
  *pulls/50/*) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
  *shop/api/pulls/7/*) input="[$(commit dddddddddddd 'Draw it there')]" ;;
  *pulls/7/*) input="[$(commit aaaaaaaaaaaa 'Store data instead of a picture\n\nmore')]" ;;
  *pulls/12/*) input="[$(for word in 'Revert it' 'Replace it' 'Text rather than ink' 'Go back to ink' 'Switch to ink' 'Undo ink' 'Drop ink' 'Remove ink' 'Delete ink' 'Plain words'; do commit eeeeeeeeeeee "$word"; echo ,; done)$(commit ffffffffffff 'More plain words')]" ;;
  *) input="[$(commit bbbbbbbbbbbb 'Merge branch main into drop-data'),$(commit cccccccccccc 'Add a title')]" ;;
esac
while [ $# -gt 0 ]; do [ "$1" = -q ] && filter=$2; shift; done
jq -r "$filter" <<< "$input"
GH
chmod +x "$work_dir/bin/gh"
PATH=$work_dir/bin:$PATH
cd "$work_dir/shop"
git init -q -b main
git config user.name t
git config user.email t@example.test
save() { git add -A; git commit -qm "$1"; }
seq 20 > src/ticket.ts; save 'Print a ticket (#2)'
git mv src/ticket.ts src/receipt.ts; save 'Call it a receipt (#3)'
git switch -qc receipt; echo more >> src/receipt.ts; save 'No number'
git switch -q main; echo x > other.ts; save 'Another file'
git merge -q --no-ff -m 'Merge pull request #4 from shop/receipt' receipt
echo again >> src/receipt.ts; save 'Fix a crash (#50)'

run() { local output status=0; output=$(bash "$script" "$@" 2>&1) || status=$?; printf '%s\nstatus %s' "$output" "$status"; }
numbers() { run "$@" | sed -nE 's/^#([0-9]+) .*/\1/p' | paste -sd ' ' -; }

output=$(run --search receipt)
expect_eq "the one closed without a merge comes first" '#7 closed, not merged 2024-02-01 Receipt as data
#9 merged 2024-03-01 Receipt picture' "$(grep '^#' <<< "$output")"
expect_contains "a commit that took another way is marked" '2024-01-01 aaaaaaaaaa Store data instead of a picture   <- changed course?' "$output"
expect_eq "a plain one and a merge of the main branch are not" 1 "$(grep -c 'changed course' <<< "$output")"
expect_contains "they are counted" "2 pull requests, 1 of them closed without a merge" "$output"
expect_eq "each way to say so is marked" 9 "$(run --search till | grep -c 'changed course')"
expect_contains "one that is open shows as open" "#12 open" "$(run --search till)"
expect_eq "each search adds its own" '7 12 9' "$(numbers --search receipt --search till)"
output=$(run --search receipt --repo shop/api)
expect_contains "another repo is searched too" "shop/api#7 merged 2024-05-01 Receipt on the server
    2024-01-01 dddddddddd Draw it there" "$output"
expect_contains "and its number is not taken for this repo's" "3 pull requests, 1 of them" "$output"

output=$(run ./src/receipt.ts)
expect_eq "a file finds its merged ones, a real merge and the closed ones, its old name's too" '7 6 4 3 2' "$(numbers ./src/receipt.ts)"
expect_contains "a number that is no pull request does not end the list" "named in git but no pull request here: #50" "$output"
expect_contains "it says how far back the closed ones go" "the last 300 closed ones were looked at" "$output"
expect_contains "and whose files it could not all see" "too many files to see all of them: #8" "$output"
expect_eq "a folder too" '8 7 10 6 4 3 2' "$(numbers src/)"
expect_eq "from a folder inside, by another way or a full path" '7 6 4 3 2|7 6 4 3 2|7 6 4 3 2' "$(cd src && numbers receipt.ts)|$(cd src && numbers ../src/./receipt.ts)|$(numbers "$work_dir/shop/src/receipt.ts")"
expect_eq "the whole repo" '8 7 10 6 4 3 2' "$(numbers .)"
git switch -qc work; git reset -q --hard main~2; sed -i.bak 1s/1/one/ src/receipt.ts; rm src/*.bak; save 'Stacked (#5)'; git merge -q main -m 'Take main in' > /dev/null
expect_eq "on a branch that took the main one in, its own and the main one's" '7 6 5 4 3 2' "$(numbers src/receipt.ts)"
git mv src/receipt.ts src/slip.ts; save 'Call it a slip'
expect_eq "renamed on the branch, the same" '7 6 5 4 3 2' "$(numbers src/slip.ts)"
git rm -q src/slip.ts; save 'No more slips'
expect_eq "deleted, the same" '7 6 5 4 3 2' "$(numbers src/slip.ts)"
git reset -q --hard main
echo 1 > src/café.ts; save 'Coffee (#11)'; git mv src/café.ts src/coffee.ts; save 'Plain letters'
expect_eq "an earlier name with an accent" '10 11' "$(numbers src/coffee.ts)"
ln -s "$work_dir/shop" "$work_dir/link"
expect_eq "through a link to the repo" '7 6 4 3 2' "$(numbers "$work_dir/link/src/receipt.ts")"
echo 'nothing like the others' > solo.ts; save 'Alone (#50)'
output=$(run solo.ts)
expect_contains "a number that is no pull request is not counted" "0 pull requests, 0 of them" "$output"
expect_contains "and the advice for none is given" "try other words" "$output"
expect_eq "one found twice is named once" 1 "$(run --search receipt src/receipt.ts | grep -c '^#7')"
expect_contains "a wrong name is said" "git has never known src/reciept.ts" "$(run src/reciept.ts)"
expect_contains "a file outside the repo is refused" "/elsewhere is outside $work_dir/shop
status 1" "$(run /elsewhere)"

expect_contains "finding none is not proof" "try other words" "$(run --search nothing)"
expect_contains "a search that is cut short is said" '"many" has more than 100 pull requests; use narrower words' "$(run --search many)"
expect_contains "and what was not read is named" "commits not read, use narrower words: #10" "$(run --search many)"
expect_contains "an open one is read before the merged ones" "#12 open" "$(run --search many --search till)"
expect_contains "another repo's number says so there too" "words: other/shop#10" "$(run --search many --repo other/shop --search nothing | sed 's/words: #[^o]*/words: /')"
expect_contains "no words and no file is a usage error" "status 2" "$(run)"
expect_contains "another repo needs words" "status 2" "$(run --repo shop/api src/receipt.ts)"
for call in '--state all' is:unmerged pulls/7; do
  expect_contains "GitHub out of reach is said: $call" "could not be read: no network
status 1" "$(GH_DOWN=$call run --search receipt src/receipt.ts)"
done
expect_contains "outside a repo it says so" "not inside a git repo
status 1" "$(cd "$work_dir" && run --search receipt)"

exit "$failures"

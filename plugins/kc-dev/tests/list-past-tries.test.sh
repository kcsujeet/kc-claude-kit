#!/usr/bin/env bash
# Tests skills/plan/scripts/list-past-tries.sh against a small repo and a stand-in for gh: an approach that was dropped shows,
# in a pull request closed without a merge and in the commits a squash hid.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
script=$(dirname "$tests_dir")/skills/plan/scripts/list-past-tries.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

mkdir -p "$work_dir/bin" "$work_dir/shop/src"
cat > "$work_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
[ -z "${GH_DOWN:-}" ] || { echo "no network" >&2; exit 1; }
filter='' input=''
case "$*" in
  *is:unmerged*) input='[{"number":7,"state":"CLOSED","closedAt":"2024-02-01T00:00:00Z","title":"Receipt as data","files":[{"path":"src/receipt.ts"},{"path":"src/other.ts"}]},{"number":8,"state":"CLOSED","closedAt":"2024-02-02T00:00:00Z","title":"Colours","files":[{"path":"src/receipt.ts.md"}]}]' ;;
  *"pr list"*nothing*) input='[]' ;;
  *"pr list"*) input='[{"number":9,"state":"MERGED","closedAt":"2024-03-01T00:00:00Z","title":"Receipt picture"},{"number":7,"state":"CLOSED","closedAt":"2024-02-01T00:00:00Z","title":"Receipt as data"}]' ;;
  *pulls/7/commits*) input='[{"sha":"aaaaaaaaaaaa","commit":{"author":{"date":"2024-01-01T00:00:00Z"},"message":"Store data instead of a picture\n\nmore"}}]' ;;
  *) input='[{"sha":"bbbbbbbbbbbb","commit":{"author":{"date":"2024-01-02T00:00:00Z"},"message":"Merge branch main into drop-data"}},{"sha":"cccccccccccc","commit":{"author":{"date":"2024-01-03T00:00:00Z"},"message":"Add a title"}}]' ;;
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
echo 1 > src/receipt.ts; git add -A; git commit -qm 'Print a receipt (#3)'
echo 2 > src/receipt.ts; git commit -qam 'Merge pull request #4 from shop/receipt'
echo 3 > src/receipt.ts; git commit -qam 'No number'

run() { local output status=0; output=$(bash "$script" "$@" 2>&1) || status=$?; printf '%s\nstatus %s' "$output" "$status"; }
output=$(run --search receipt)
expect_eq "the one closed without a merge comes first" '#7 closed, not merged 2024-02-01 Receipt as data
#9 merged 2024-03-01 Receipt picture' "$(grep '^#' <<< "$output")"
expect_contains "a commit that took another way is marked" '2024-01-01 aaaaaaaaaa Store data instead of a picture   <- changed course?' "$output"
expect_eq "a plain one and a merge of the main branch are not" 1 "$(grep -c 'changed course' <<< "$output")"
expect_contains "they are counted" "2 pull requests, 1 of them closed without a merge" "$output"
output=$(run ./src/receipt.ts)
expect_eq "a file finds its merged ones and the closed one that changed it" '7 4 3' "$(sed -nE 's/^#([0-9]+) .*/\1/p' <<< "$output" | paste -sd ' ' -)"
expect_contains "and how far back the closed ones go" "the last 300 closed ones were checked" "$output"
expect_eq "a folder too" '8 7 4 3' "$(run src/ | sed -nE 's/^#([0-9]+) .*/\1/p' | paste -sd ' ' -)"
expect_eq "one found twice is named once" 1 "$(run --search receipt src/receipt.ts | grep -c '^#7')"
expect_contains "finding none is not proof" "try other words" "$(run --search nothing)"
expect_contains "no words and no file is a usage error" "status 2" "$(run)"
expect_contains "GitHub out of reach is said" "could not be read: no network
status 1" "$(GH_DOWN=1 run --search receipt)"
sed 's/^MAX_PULLS=60/MAX_PULLS=1/' "$script" > "$work_dir/short.sh"
expect_contains "what was not read is named" "not read, use narrower words: #9" "$(bash "$work_dir/short.sh" --search receipt)"

exit "$failures"

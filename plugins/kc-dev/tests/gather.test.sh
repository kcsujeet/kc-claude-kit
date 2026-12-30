#!/usr/bin/env bash
# Tests skills/review/scripts/gather.sh: what it saves, how it sizes a change, which pages it names, and that
# it leaves the repo as it was.
set -euo pipefail

gather=$(cd "$(dirname "$0")/.." && pwd)/skills/review/scripts/gather.sh
work_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work_dir"' EXIT
failures=0
expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (expected '$2', got '$3')"; failures=$((failures + 1)); fi; }
expect_has() { case "$3" in *"$2"*) echo "ok   $1" ;; *) echo "FAIL $1 (no '$2' in: $3)"; failures=$((failures + 1)) ;; esac; }

repo=$work_dir/shop
git init -q -b main "$repo"
cd "$repo"
git config user.name t
git config user.email t@example.test
mkdir -p src
echo 'export const total = 1' > src/total.ts
echo 'export const label = "a"' > src/label.ts
git add -A
git commit -qm base
git checkout -qb work

# run_gather <name> <args>: gathers into a folder of that name and prints what gather.sh printed.
run_gather() {
  local name=$1
  shift
  bash "$gather" "$@" --out "$work_dir/$name" 2>&1
}

printf 'export const total = (value: any) => value!.sum\n' > src/total.ts
echo 'export const badge = 1' > src/badge.ts
git add src/total.ts
status_before=$(git status --porcelain)
output=$(run_gather small --branch main)
expect "staged and new files are both in the change" "src/badge.ts src/total.ts" "$(sort "$work_dir/small/files.txt" | paste -sd' ' -)"
expect_has "a small change is small" "size: small (2 files and 3 lines" "$output"
expect_has "the pages for its files are named" "rules/types.md" "$output"
expect_has "a scan's hits are kept" "src/total.ts:1" "$(cat "$work_dir/small/scans.txt")"
expect_has "a scan's hits carry its name" "## clarity-any-types (1)" "$(cat "$work_dir/small/scans.txt")"
expect "the repo is left as it was" "$status_before" "$(git status --porcelain)"
expect "the commit and branch are kept for the record" "$(printf '%s\twork' "$(git rev-parse HEAD)")" "$(cat "$work_dir/small/head.txt")"

mkdir -p src/payments
echo 'export const pay = 1' > src/payments/pay.ts
expect_has "a risky path makes it full" "size: full (3 files and 4 lines outside tests; risky: src/payments/pay.ts)" "$(run_gather risky --branch main)"
mv src/payments/pay.ts src/payments/pay.test.ts
expect_has "a test on a risky path does not" "size: small" "$(run_gather test --branch main)"
rm src/payments/pay.test.ts
echo 'pay = 1' > src/payments/test_pay.py
expect_has "nor does a Python test" "size: small" "$(run_gather python --branch main)"
rm src/payments/test_pay.py
seq 1 201 | sed 's/^/export const n = /' > src/long.ts
expect_has "more than 200 lines makes it full" "size: full (3 files" "$(run_gather long --branch main)"
rm src/long.ts
for number in 1 2 3 4; do echo 'export const n = 1' > "src/n$number.ts"; done
expect_has "more than 5 files makes it full" "size: full (6 files" "$(run_gather many --branch main)"
rm src/n?.ts

git rm -q src/label.ts
run_gather deleted --branch main > /dev/null
expect_has "a deleted file is in the change" "src/label.ts" "$(cat "$work_dir/deleted/files.txt")"

status=0; bash "$gather" --branch main --out "$repo/out" > /dev/null 2>&1 || status=$?
expect "a folder inside the repo is refused" 1 "$status"
expect "and is not made" no "$([ -e "$repo/out" ] && echo yes || echo no)"
status=0; run_gather none --branch nowhere > /dev/null || status=$?
expect "an unknown base is refused" 1 "$status"
status=0; run_gather none > /dev/null || status=$?
expect "no change named is a usage error" 2 "$status"
git checkout -q -f main
git clean -qfd
expect_has "an empty change says so" "the change is empty" "$(run_gather empty --branch main || true)"

# Sizes at the limit, a scan with many hits, and names git would quote.
for number in 1 2 3 4 5; do seq 1 40 | sed 's/^/export const n = /' > "src/n$number.ts"; done
expect_has "5 files and 200 lines are still small" "size: small (5 files and 200 lines" "$(run_gather limit --branch main)"
rm src/n?.ts
seq 1 61 | sed 's/.*/export const n&: any = &/' > src/loose.ts
output=$(run_gather hits --branch main)
hits_file=$work_dir/hits/scans.txt
expect "60 hits of a scan are kept" 60 "$(grep -c 'src/loose.ts:.*any' <(sed -n '/^## clarity-any-types/,/\] \.\.\./p' "$hits_file"))"
rest_command=$(sed -n '/^## clarity-any-types/,/\] \.\.\./s/^\[[0-9]*\] \.\.\. 1 more: //p' "$hits_file")
expect "and the printed command gives them all" 61 "$(cd / && cd "$repo" && bash -c "$rest_command" | grep -c '')"
expect_has "the total counts what was cut" "scan hits: $(($(grep -vc '^## \|^\[[0-9]*\] \.\.\. ' "$hits_file") + $(grep -c '^\[[0-9]*\] \.\.\. 1 more' "$hits_file")))" "$output"
expect "every line but the headings has its own number, in order" "$(seq 1 "$(grep -vc '^## ' "$hits_file")" | paste -sd' ' -)" \
  "$(sed -n 's/^\[\([0-9]*\)\] .*/\1/p' "$hits_file" | paste -sd' ' -)"
expect_has "the head is printed" "head: $(git rev-parse HEAD)" "$output"
rm src/loose.ts
echo 'export const accent = 1' > src/é.ts
expect_has "a name with an accent gets its pages" "rules/types.md" "$(run_gather accent --branch main)"
expect "and is written as it is" "src/é.ts" "$(cat "$work_dir/accent/files.txt")"
rm src/é.ts
# A scan that breaks is named, so its silence is not read as a clean change.
cp -R "$(dirname "$gather")/../../.." "$work_dir/plugin"
printf 'echo "cannot read it" >&2\nexit 3\n' > "$work_dir/plugin/skills/review/scans/clarity/broken.sh"
echo 'export const badge = 2' > src/badge.ts
bash "$work_dir/plugin/skills/review/scripts/gather.sh" --branch main --out "$work_dir/broken" > /dev/null
rm src/badge.ts
expect "a scan that breaks is named" "cannot read it this scan failed" "$(sed -n '/^## clarity-broken/,/^## /p' "$work_dir/broken/scans.txt" | sed '/^##/d; s/^\[[0-9]*\] //' | paste -sd' ' -)"
status=0; bash "$gather" --branch main --out out > /dev/null 2>&1 || status=$?
expect "a relative folder is refused" 1 "$status"
status=0; run_gather none 7 --branch main > /dev/null || status=$?
expect "a pull request and a branch together are a usage error" 2 "$status"

# A pull request is read through gh; a stand-in answers for it. Its head is only on the remote.
git init -q --bare "$work_dir/remote.git"
git remote add origin "$work_dir/remote.git"
git push -q origin main
git fetch -q origin
git remote set-head origin main
git checkout -q -b theirs
echo 'export const due = new Date()' > src/due.ts
git add -A
git commit -qm "Due dates"
head=$(git rev-parse HEAD)
git push -q origin "HEAD:refs/pull/7/head"
expect_has "the default base is origin's default branch" "size: small (1 files and 1 lines" "$(run_gather default --branch)"
git diff main > "$work_dir/pr.diff"
git checkout -q main
git branch -q -D theirs
mkdir -p "$work_dir/bin"
cat > "$work_dir/bin/gh" <<GH
#!/usr/bin/env bash
if [ "\$2" = view ]; then echo $head; else cat "$work_dir/pr.diff"; fi
GH
chmod +x "$work_dir/bin/gh"
output=$(PATH="$work_dir/bin:$PATH" run_gather pr 7)
expect "a pull request is recorded under no branch" "$(printf '%s\t' "$head")" "$(cat "$work_dir/pr/head.txt")"
expect "a pull request is recorded under no branch" "$(printf '%s\t' "$head")" "$(cat "$work_dir/pr/head.txt")"
expect "a pull request's files are read" "src/due.ts" "$(cat "$work_dir/pr/files.txt")"
expect_has "one that is not checked out gets a checkout" "checkout: $work_dir/pr/checkout" "$output"
expect "which holds its files" "export const due = new Date()" "$(cat "$work_dir/pr/checkout/src/due.ts")"
expect_has "the pages for a file it adds are named" "rules/datetime.md" "$output"
expect "the person's branch stays" main "$(git branch --show-current)"
git worktree remove --force "$work_dir/pr/checkout"
git checkout -q "$head"
output=$(PATH="$work_dir/bin:$PATH" run_gather at-head 7)
case "$output" in *checkout:*) expect "one that is checked out needs none" none "$output" ;; *) expect "one that is checked out needs none" "" "" ;; esac

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"

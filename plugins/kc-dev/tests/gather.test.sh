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

# run <name> <args>: gathers into a folder of that name and prints what gather.sh printed.
run() {
  local name=$1
  shift
  bash "$gather" "$@" --out "$work_dir/$name" 2>&1
}

printf 'export const total = (value: any) => value!.sum\n' > src/total.ts
echo 'export const badge = 1' > src/badge.ts
git add src/total.ts
status_before=$(git status --porcelain)
output=$(run small --branch main)
expect "staged and new files are both in the change" "src/badge.ts src/total.ts" "$(sort "$work_dir/small/files.txt" | paste -sd' ' -)"
expect_has "a small change is small" "size: small (2 files and 3 lines" "$output"
expect_has "the pages for its files are named" "rules/types.md" "$output"
expect_has "a scan's hits are kept" "src/total.ts:1" "$(cat "$work_dir/small/scans.txt")"
expect_has "a scan's hits carry its name" "## clarity-any-types (1)" "$(cat "$work_dir/small/scans.txt")"
expect "the repo is left as it was" "$status_before" "$(git status --porcelain)"

mkdir -p src/payments
echo 'export const pay = 1' > src/payments/pay.ts
expect_has "a risky path makes it full" "size: full (3 files and 4 lines outside tests; risky: src/payments/pay.ts)" "$(run risky --branch main)"
mv src/payments/pay.ts src/payments/pay.test.ts
expect_has "a test on a risky path does not" "size: small" "$(run test --branch main)"
rm src/payments/pay.test.ts
echo 'pay = 1' > src/payments/test_pay.py
expect_has "nor does a Python test" "size: small" "$(run python --branch main)"
rm src/payments/test_pay.py
seq 1 201 | sed 's/^/export const n = /' > src/long.ts
expect_has "more than 200 lines makes it full" "size: full (3 files" "$(run long --branch main)"
rm src/long.ts
for number in 1 2 3 4; do echo 'export const n = 1' > "src/n$number.ts"; done
expect_has "more than 5 files makes it full" "size: full (6 files" "$(run many --branch main)"
rm src/n?.ts

git rm -q src/label.ts
run deleted --branch main > /dev/null
expect_has "a deleted file is in the change" "src/label.ts" "$(cat "$work_dir/deleted/files.txt")"

status=0; bash "$gather" --branch main --out "$repo/out" > /dev/null 2>&1 || status=$?
expect "a folder inside the repo is refused" 1 "$status"
expect "and is not made" no "$([ -e "$repo/out" ] && echo yes || echo no)"
status=0; run none --branch nowhere > /dev/null || status=$?
expect "an unknown base is refused" 1 "$status"
status=0; run none > /dev/null || status=$?
expect "no change named is a usage error" 2 "$status"
git checkout -q -f main
git clean -qfd
expect_has "an empty change says so" "the change is empty" "$(run empty --branch main || true)"

# A pull request is read through gh; a stand-in answers for it.
mkdir -p "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'GH'
#!/usr/bin/env bash
if [ "$2" = view ]; then echo 1111111111111111111111111111111111111111; else
  printf 'diff --git a/src/total.ts b/src/total.ts\n--- a/src/total.ts\n+++ b/src/total.ts\n@@ -1 +1 @@\n-export const total = 1\n+export const total = 2\n'
fi
GH
chmod +x "$work_dir/bin/gh"
output=$(PATH="$work_dir/bin:$PATH" run pr 7)
expect "a pull request's files are read" "src/total.ts" "$(cat "$work_dir/pr/files.txt")"
expect_has "a checkout at another commit is said" "the checkout is not at this head" "$output"

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"

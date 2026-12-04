#!/usr/bin/env bash
# Tests skills/simplicity/scripts/construct-variants.sh (simplicity §P13): it counts the files that write
# a job each way and says follow (one way in use), ask (two or more) or none, so a choice between a
# repo's ways is asked with numbers and never picked silently. Unlike areas: retries, logging, dates.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
script="$(dirname "$tests_dir")/skills/simplicity/scripts/construct-variants.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
passes=0
failures=0
expect_has() {
  case "$3" in *"$2"*) echo "ok   $1"; passes=$((passes + 1)) ;; *) echo "FAIL $1"; echo "     missing: $2"; echo "     in:      $3"; failures=$((failures + 1)) ;; esac
}

git init -q -b main "$work/shop"
mkdir -p "$work/shop/src/http" "$work/shop/lib" "$work/shop/src/ui"
printf 'withRetry(() => post("/pay"))\n' > "$work/shop/src/http/payments.ts"
printf 'withRetry(() => get("/catalog"))\n' > "$work/shop/src/http/catalog.ts"
printf 'for (let attempt = 0; attempt < 3; attempt++) {}\n' > "$work/shop/src/http/search.ts"
printf 'logger.error("no carrier")\n' > "$work/shop/lib/shipping.py"
printf 'formatDate(d)\n' > "$work/shop/src/ui/receipt.ts"
git -C "$work/shop" add -A
run() { bash "$script" --root "$work/shop" "$@"; }

expect_has "§P13: two ways in use: ask with the counts" "verdict: ask: 2 variants in use (helper 2, loop 1)" "$(run --in src/http 'helper=withRetry\(' 'loop=for \(let attempt')"
expect_has "§P13: one way in use: follow it" "verdict: follow: logger (1 files)" "$(run --in lib 'logger=logger\.error\(' 'print=print\(')"
expect_has "§P13: no way in use: none" "verdict: none" "$(run --in src/ui 'library=dayjs\(' 'builtin=toLocaleDateString\(')"
expect_has "each way names example files" "e.g. src/http/catalog.ts, src/http/payments.ts" "$(run --in src/http 'helper=withRetry\(' 'loop=for \(let attempt')"
expect_has "one variant is a usage error" "give two or more variants" "$(run 'helper=withRetry\(' 2>&1 || true)"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

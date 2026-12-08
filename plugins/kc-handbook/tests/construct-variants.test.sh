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
run_construct_variants() { bash "$script" --root "$work/shop" "$@"; }

# The ask, follow and none verdicts are pinned by tests/lookups/simplicity/construct-variants/cases/.
expect_has "§P13: each way names its example files" "e.g. src/http/catalog.ts, src/http/payments.ts" "$(run_construct_variants --in src/http 'helper=withRetry\(' 'loop=for \(let attempt')"
expect_has "one variant is a usage error" "give two or more variants" "$(run_construct_variants 'helper=withRetry\(' 2>&1 || true)"
expect_has "--in with no value is a usage error" "usage: construct-variants.sh" "$(run_construct_variants 'a=x' 'b=y' --in 2>&1 || true)"
mkdir -p "$work/loose"
expect_has "a folder outside git is a usage error" "not a git work tree" "$(bash "$script" --root "$work/loose" 'a=x' 'b=y' 2>&1 || true)"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

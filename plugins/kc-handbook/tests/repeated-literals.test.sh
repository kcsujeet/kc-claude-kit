#!/usr/bin/env bash
# Tests skills/simplicity/scripts/repeated-literals.sh options (simplicity §P1); its hits and misses are
# pinned by tests/sweeps/simplicity/repeated-literals/. --min sets the shortest literal checked.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
script="$(dirname "$tests_dir")/skills/simplicity/scripts/repeated-literals.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
passes=0
failures=0
expect_has() {
  case "$3" in *"$2"*) echo "ok   $1"; passes=$((passes + 1)) ;; *) echo "FAIL $1"; echo "     missing: $2"; echo "     in:      $3"; failures=$((failures + 1)) ;; esac
}

git init -q -b main "$work/shop"
mkdir -p "$work/shop/app" "$work/shop/spec"
printf "STATUS = 'pending'\n" > "$work/shop/app/order.rb"
printf "expect(order.status).to eq('pending')\n" > "$work/shop/spec/order_spec.rb"
git -C "$work/shop" add -A
cat > "$work/added.diff" <<'DIFF'
diff --git a/spec/order_spec.rb b/spec/order_spec.rb
new file mode 100644
--- /dev/null
+++ b/spec/order_spec.rb
@@ -0,0 +1 @@
+expect(order.status).to eq('pending')
DIFF

[ -z "$(bash "$script" "$work/added.diff" "$work/shop")" ] || { echo "FAIL the default --min skips 'pending'"; failures=$((failures + 1)); }
expect_has "--min 5 checks it" "spec/order_spec.rb:1: [repeated literal] \"pending\" also at app/order.rb:1" "$(bash "$script" "$work/added.diff" "$work/shop" --min 5)"
expect_has "a --min that is not a number is a usage error" "usage" "$(bash "$script" "$work/added.diff" "$work/shop" --min many 2>&1 || true)"
bash "$script" "$work/added.diff" "$work/shop" --min many > /dev/null 2>&1 && status=0 || status=$?
expect_has "and exits 2" "2" "$status"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

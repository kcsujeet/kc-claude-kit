#!/usr/bin/env bash
# Tests for list-screens.sh: the screens a change reaches come with how to open them, a recheck lists only what the fix
# changed, a shared component lists the pages that show it, and an added screen is found next time.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
scripts="$tests_dir/../scripts"
export KC_QA_SCREENS_DIR="$work_dir/screens"
repo="$work_dir/shop"
mkdir -p "$repo/.claude"
git init -q "$repo"
git -C "$repo" remote add origin https://example.test/acme/shop.git
printf '# file glob\tscreen\topen\tdata\nsrc/cart/*\tCart\t/cart\ta cart with three items\nsrc/orders/*\tOrder history\t/orders\ttwo pages of orders\n' > "$repo/.claude/qa-screens.tsv"

# write_items <file>...: select-topics.sh's test lines for these files, on the browser.
write_items() { echo "QA=required"; for changed_file in "$@"; do echo "qa-item: $changed_file surface: browser"; done; }
list_screens() { bash "$scripts/list-screens.sh" "$@" --repo "$repo"; }

write_items src/cart/Total.tsx src/cart/Line.tsx src/orders/Row.tsx > "$work_dir/whole.txt"
whole=$(list_screens "$work_dir/whole.txt")
expect_contains "a screen comes with how to open it and its data" "screen: Cart | open: /cart | data: a cart with three items | for: src/cart/Total.tsx, src/cart/Line.tsx" "$whole"
expect_eq "each screen is listed once" 2 "$(grep -c '^screen: ' <<< "$whole")"

# A recheck reads the fix's own lines.
write_items src/orders/Row.tsx > "$work_dir/fix.txt"
expect_eq "§SC9 a recheck asks only for the changed screen" "screen: Order history | open: /orders | data: two pages of orders | for: src/orders/Row.tsx" "$(list_screens "$work_dir/fix.txt")"

# A shared component is seen where it is used.
write_items src/ui/Badge.tsx > "$work_dir/shared.txt"
printf 'name Badge (component, src/ui/Badge.tsx): 2 uses\n  src/cart/Line.tsx:4: return <p>{Badge(item)}</p>\n  src/cart/Line.test.tsx:9: Badge(item)\n' > "$work_dir/uses.txt"
expect_contains "a shared component lists the page that shows it" "screen: Cart | open: /cart | data: a cart with three items | for: src/ui/Badge.tsx" "$(list_screens "$work_dir/shared.txt" "$work_dir/uses.txt")"
expect_contains "with no list line or use it is named" "unlisted: src/ui/Badge.tsx" "$(list_screens "$work_dir/shared.txt")"

cp "$repo/.claude/qa-screens.tsv" "$work_dir/committed.tsv"
# What a QA run learns is there the next time, for every checkout of the repo, and the repo's files are untouched.
list_screens --add 'src/ui/Badge*' 'Product page' '/products/7' 'a product on sale' > /dev/null
list_screens --add 'src/ui/Badge*' 'Product page' '/products/7' 'a product on sale' > /dev/null
expect_eq "an added screen is written once" 1 "$(grep -c Badge "$KC_QA_SCREENS_DIR/shop.tsv")"
expect_contains "and found next time" "screen: Product page | open: /products/7" "$(list_screens "$work_dir/shared.txt")"
expect_eq "the repo's own list is untouched" "" "$(diff "$work_dir/committed.tsv" "$repo/.claude/qa-screens.tsv")"
printf 'src/ui/Icon*\tHelp page\t/help\tany\n' > "$KC_QA_SCREENS_DIR/shop+team.tsv"
write_items src/ui/Icon.tsx > "$work_dir/icon.txt"
printf 'src/ui/Icon*\tAdmin page\t/admin\tany\n' > "$KC_QA_SCREENS_DIR/shop-admin.tsv"
expect_not_contains "another repo's list is not, though its name starts the same" "Admin page" "$(list_screens "$work_dir/icon.txt")"
expect_contains "a second list for the repo is read too" "screen: Help page" "$(list_screens "$work_dir/icon.txt")"

printf 'QA=required\nqa-item: api/orders.rb surface: api\n' > "$work_dir/api.txt"
expect_eq "an API-only change lists no screen" "" "$(list_screens "$work_dir/api.txt")"
printf 'WALK=required\nwalk-item: src/ui/Cart.tsx surface: browser\n' > "$work_dir/legacy.txt"
expect_eq "an older walk-item line lists the same screens as qa-item" "$(write_items src/ui/Cart.tsx > "$work_dir/new-key.txt"; list_screens "$work_dir/new-key.txt")" "$(list_screens "$work_dir/legacy.txt")"
get_status() { local status=0; "$@" > /dev/null 2>&1 || status=$?; echo "$status"; }
expect_eq "an add with a field missing is refused" 2 "$(get_status list_screens --add 'src/*' Cart)"
cp "$KC_QA_SCREENS_DIR/shop.tsv" "$work_dir/before-add.tsv"
for bad_field in '' $'two\tfields' $'two\nlines'; do
  expect_eq "an add with an empty or split field is refused: $(printf '%q' "$bad_field")" 2 "$(get_status list_screens --add 'src/*' Cart /cart "$bad_field")"
done
expect_eq "and writes nothing" "" "$(diff "$work_dir/before-add.tsv" "$KC_QA_SCREENS_DIR/shop.tsv")"
mkdir "$KC_QA_SCREENS_DIR/shop+gone.tsv.d" && ln -s "$KC_QA_SCREENS_DIR/shop+gone.tsv.d" "$KC_QA_SCREENS_DIR/shop+locked.tsv" && chmod 000 "$KC_QA_SCREENS_DIR/shop+gone.tsv.d"
expect_contains "a list that is there and cannot be read is named" "cannot read $KC_QA_SCREENS_DIR/shop+locked.tsv" "$(list_screens "$work_dir/icon.txt" 2>&1 || true)"
chmod 700 "$KC_QA_SCREENS_DIR/shop+gone.tsv.d"
expect_eq "an unreadable file is refused" 2 "$(get_status list_screens "$work_dir/none.txt")"

finish


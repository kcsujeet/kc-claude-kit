#!/usr/bin/env bash
# Tests scripts/trace-uses.sh against a small shop repo and a sibling storefront repo, both built
# in a scratch directory and changed by a real commit, so the diff is git's own. The list is what
# correctness §B8 has the topic judge, one verdict per use, so a use the list misses is one no topic
# is asked about.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
trace_uses="$(dirname "$tests_dir")/scripts/trace-uses.sh"

shop="$work_dir/shop"
storefront="$work_dir/storefront"
mkdir -p "$shop/src" "$shop/db/migrate" "$shop/app/models" "$shop/config" "$shop/spec/models" \
  "$storefront/src"

write() { mkdir -p "$(dirname "$1")"; cat > "$1"; }

write "$shop/src/price.ts" <<'EOF'
export function formatPrice(amount: number) {
  return `$${amount}`
}
EOF
write "$shop/src/cart.ts" <<'EOF'
import { formatPrice } from './price'

export const cartLabel = (total: number) => formatPrice(total)
EOF
write "$shop/src/cart.test.ts" <<'EOF'
import { cartLabel } from './cart'
test('label', () => expect(cartLabel(2)).toBe('$2'))
EOF
write "$shop/src/OrderCard.tsx" <<'EOF'
interface OrderCardProps {
  total: number
  currency: string
}

export function OrderCard({ total, currency }: OrderCardProps) {
  return <p>{total} {currency}</p>
}
EOF
write "$shop/src/Checkout.tsx" <<'EOF'
import { OrderCard } from './OrderCard'

export function Checkout() {
  return <OrderCard total={3} currency="EUR" />
}
EOF
write "$shop/src/receipt.ts" <<'EOF'
export function receiptLine(order: { currency: string }) {
  return order.currency
}
EOF
write "$shop/db/migrate/001_create_orders.rb" <<'EOF'
class CreateOrders < ActiveRecord::Migration[7.1]
  def change
    create_table :orders
  end
end
EOF
write "$shop/app/models/order.rb" <<'EOF'
class Order < ApplicationRecord
  def shipped?
    fulfilment_state == "shipped"
  end
end
EOF
write "$shop/spec/models/order_spec.rb" <<'EOF'
RSpec.describe Order do
  it { expect(Order.new(fulfilment_state: "shipped")).to be_shipped }
end
EOF
write "$shop/config/routes.rb" <<'EOF'
Rails.application.routes.draw do
end
EOF
write "$storefront/src/refund.ts" <<'EOF'
export const refund = (id: string) => fetch(`/orders/${id}/refund`)
export const refundUrl = '/orders/:id/refund'
EOF

for repo in "$shop" "$storefront"; do
  git -C "$repo" init -q
  git -C "$repo" add -A
  git -C "$repo" -c user.email=t@example.com -c user.name=t commit -qm base
done

# The change: formatPrice takes cents, OrderCard drops its currency prop, a column is added and a
# route is added.
write "$shop/src/price.ts" <<'EOF'
export function formatPrice(amountInCents: number) {
  return `$${amountInCents / 100}`
}
EOF
write "$shop/src/OrderCard.tsx" <<'EOF'
interface OrderCardProps {
  total: number
}

export function OrderCard({ total }: OrderCardProps) {
  return <p>{total}</p>
}
EOF
write "$shop/db/migrate/002_add_fulfilment_state.rb" <<'EOF'
class AddFulfilmentState < ActiveRecord::Migration[7.1]
  def change
    add_column :orders, :fulfilment_state, :string, null: false, default: "new"
  end
end
EOF
write "$shop/config/routes.rb" <<'EOF'
Rails.application.routes.draw do
  post '/orders/:id/refund', to: 'refunds#create'
end
EOF
git -C "$shop" add -A
git -C "$shop" -c user.email=t@example.com -c user.name=t commit -qm change
git -C "$shop" diff HEAD~1 HEAD > "$work_dir/change.diff"

out=$(cd "$shop" && bash "$trace_uses" "$work_dir/change.diff" --also "$storefront")
# A sandboxed shell denied the system temp folder gets the same list, its scratch folder beside the diff.
# shellcheck source=../../kc-handbook/tests/lib/denied-system-temp.sh
. "$tests_dir/../../kc-handbook/tests/lib/denied-system-temp.sh"
denied_temp_bin=$(kc_make_denied_temp_bin "$work_dir")
expect_eq "the system temp folder denied: the same uses" "$out" "$(cd "$shop" && PATH="$denied_temp_bin:$PATH" bash "$trace_uses" "$work_dir/change.diff" --also "$storefront")"

# --- what the diff changes is listed by name ------------------------------------------------
expect_contains "a changed function is a name" "name formatPrice (definition, src/price.ts)" "$out"
expect_contains "a removed prop is a name" "name currency (member, src/OrderCard.tsx)" "$out"
expect_contains "a changed component is a name" "name OrderCard (component, src/OrderCard.tsx)" "$out"
expect_contains "an added column is a name" "name fulfilment_state (field, db/migrate/002_add_fulfilment_state.rb)" "$out"
expect_contains "a route is a name" "name /orders/:id/refund (route, config/routes.rb)" "$out"
expect_eq "the table an add_column names is not a name" "" "$(printf '%s\n' "$out" | grep '^name orders ' || true)"
expect_eq "an option value is not a name" "" "$(printf '%s\n' "$out" | grep -E '^name (string|new) ' || true)"

# --- every use, in other files and the sibling repo ------------------------------------------
expect_contains "a caller in another file is a use" "  src/cart.ts:3: export const cartLabel = (total: number) => formatPrice(total)" "$out"
expect_contains "a caller passing the removed prop is a use" "  src/Checkout.tsx:4:   return <OrderCard total={3} currency=\"EUR\" />" "$out"
expect_contains "a model reading the new column is a use" "  app/models/order.rb:3:     fulfilment_state == \"shipped\"" "$out"
expect_contains "a use in the sibling repo is listed under its path" "$storefront/src/refund.ts:2: export const refundUrl = '/orders/:id/refund'" "$out"
expect_contains "a member read in an unrelated file is listed for judging" "  src/receipt.ts:2:   return order.currency" "$out"

# --- lines the diff adds, and a definition, are not uses -------------------------------------
expect_eq "a line the diff adds is not a use" "" "$(printf '%s\n' "$out" | grep -F 'src/price.ts:1:' || true)"
expect_eq "the migration's own line is not a use" "" "$(printf '%s\n' "$out" | grep -F '002_add_fulfilment_state.rb:3:' || true)"
expect_contains "the import of a changed function is a use" "  src/cart.ts:1: import { formatPrice } from './price'" "$out"
expect_contains "formatPrice has two uses (import and call)" "name formatPrice (definition, src/price.ts): 2 uses" "$out"

# --- the tests that cover the uses ------------------------------------------------------------
expect_contains "a use's own test file is listed" "  src/cart.test.ts" "$out"
expect_contains "a Ruby spec named after a use file is listed" "  spec/models/order_spec.rb" "$out"
expect_eq "the summary counts names, uses and tests" \
  "$(printf '%s\n' "$out" | grep -c '^name ') names" \
  "$(printf '%s\n' "$out" | sed -n 's/^summary: \([0-9]*\) names.*/\1 names/p')"
summary_uses=$(printf '%s\n' "$out" | sed -n 's/^summary: [0-9]* names, \([0-9]*\) uses.*/\1/p')
expect_eq "the summary's use count equals the listed uses" "$(printf '%s\n' "$out" | grep -cE '^  [^ ].*:[0-9]+: ')" "$summary_uses"

# --- a hunk that only changes a props type: the component it types is traced too ------------
props_only=$(printf '%s\n' '--- a/src/OrderCard.tsx' '+++ b/src/OrderCard.tsx' '@@ -1,3 +1,2 @@ interface OrderCardProps {' \
  '   total: number' '-  currency: string' ' }' | (cd "$shop" && bash "$trace_uses" -))
expect_contains "a hunk's enclosing type is a name (diff on stdin)" "name OrderCardProps (enclosing, src/OrderCard.tsx)" "$props_only"
expect_contains "a props type adds its component" "name OrderCard (component, src/OrderCard.tsx)" "$props_only"
expect_contains "the component's caller is a use" "  src/Checkout.tsx:4:   return <OrderCard total={3} currency=\"EUR\" />" "$props_only"

# --- a change inside a body: the function whose opening line is unchanged context is traced --
body_only=$(printf '%s\n' '--- a/src/receipt.ts' '+++ b/src/receipt.ts' '@@ -1,3 +1,3 @@' \
  ' export function receiptLine(order: { currency: string }) {' '-  return order.currency' '+  return order.currency.toUpperCase()' ' }' \
  | (cd "$shop" && bash "$trace_uses" -))
expect_contains "a body change traces the function it sits in" "name receiptLine (enclosing, src/receipt.ts)" "$body_only"
below_only=$(printf '%s\n' '--- a/src/receipt.ts' '+++ b/src/receipt.ts' '@@ -2,3 +2,3 @@' \
  '-  return order.currency' '+  return order.currency.trim()' ' }' ' export function laterHelper() {' \
  | (cd "$shop" && bash "$trace_uses" -))
expect_eq "a definition below the change is not traced" "" "$(printf '%s\n' "$below_only" | grep '^name laterHelper' || true)"

two_hunks=$(printf '%s\n' '--- a/src/receipt.ts' '+++ b/src/receipt.ts' '@@ -1,1 +1,1 @@' \
  ' export function earlierHelper() {' '@@ -9,1 +9,1 @@' '-  return 1' '+  return 2' \
  | (cd "$shop" && bash "$trace_uses" -))
expect_eq "a definition in an earlier hunk is not the next hunk's" "" "$(printf '%s\n' "$two_hunks" | grep '^name earlierHelper' || true)"

# --- --symbols traces names without a diff ----------------------------------------------------
named=$(cd "$shop" && bash "$trace_uses" --symbols 'cartLabel, receiptLine')
expect_contains "--symbols lists a named function's uses" "name cartLabel (named, -): 2 uses" "$named"
expect_contains "--symbols finds the test using it" "  src/cart.test.ts:1: import { cartLabel } from './cart'" "$named"
expect_contains "--symbols with no use says 0" "name receiptLine (named, -): 0 uses" "$named"

# --- a test edit lists no test scaffolding ------------------------------------------------------
# A test file that edits a helper, a describe block and a render wrapper names nothing: those names
# are scaffolding whose uses (every other test) say nothing about the change. A framework name in a
# production file is not traced either; the production function beside it still is.
write "$shop/src/cart.test.ts" <<'EOF'
import { cartLabel } from './cart'

function renderCart(total: number) {
  return cartLabel(total)
}

describe('cart', () => {
  beforeEach(() => {})
  it('labels', () => expect(renderCart(2)).toBe('$2'))
  test('labels again', () => expect(renderCart(3)).toBe('$3'))
})
EOF
write "$shop/src/matchers.ts" <<'EOF'
export function expect(value: number) {
  return value
}
export function describe(label: string) {
  return label
}
export function lineTotal(price: number) {
  return price * 2
}
EOF
git -C "$shop" add -A
git -C "$shop" -c user.email=t@example.com -c user.name=t commit -qm "test edit"
git -C "$shop" diff HEAD~1 HEAD > "$work_dir/test-edit.diff"
test_edit_out=$(cd "$shop" && bash "$trace_uses" "$work_dir/test-edit.diff")
expect_eq "a helper defined in a test file is not a name" "" "$(printf '%s\n' "$test_edit_out" | grep '^name renderCart ' || true)"
expect_eq "describe, it, test, expect and beforeEach in a test file are not names" "" "$(printf '%s\n' "$test_edit_out" | grep -E '^name (describe|it|test|expect|beforeEach|render) ' || true)"
expect_eq "a test-framework name defined in a production file is not a name" "" "$(printf '%s\n' "$test_edit_out" | grep -E '^name (expect|describe) ' || true)"
expect_contains "a production function beside them is still a name" "name lineTotal (definition, src/matchers.ts)" "$test_edit_out"
expect_contains "the test edit ends with a summary of just that name" "summary: 1 names" "$test_edit_out"

# --- a qualified definition is traced by its own name, not its namespace ---------------------
# `class Billing::Jobs::RefundTask` defines RefundTask; tracing `Billing` lists every file in the
# namespace, none of which uses the class. The same holds for a method defined on a named receiver
# (`def Invoice.overdue`, `function util.slugify`).
qualified=$(printf '%s\n' '--- a/app/jobs/refund_task.rb' '+++ /dev/null' '@@ -1,3 +0,0 @@' \
  '-class Billing::Jobs::RefundTask < BaseTask' '-  def run; end' '-end' \
  '--- a/app/models/invoice.rb' '+++ b/app/models/invoice.rb' '@@ -1,1 +1,1 @@' \
  '-  def Invoice.overdue' '+  def Invoice.overdue(now)' \
  '--- a/lib/util.lua' '+++ b/lib/util.lua' '@@ -1,1 +1,1 @@' \
  '-function util.slugify(text)' '+function util.slugify(text, sep)' \
  | (cd "$shop" && bash "$trace_uses" -))
expect_contains "a namespaced class is traced by its own name" "name RefundTask (definition, app/jobs/refund_task.rb)" "$qualified"
expect_contains "a method on a named receiver is traced by its own name" "name overdue (definition, app/models/invoice.rb)" "$qualified"
expect_contains "a function on a table is traced by its own name" "name slugify (definition, lib/util.lua)" "$qualified"
expect_eq "no namespace or receiver is traced as a name" "" "$(printf '%s\n' "$qualified" | grep -E '^name (Billing|Jobs|Invoice|util) ' || true)"

# --- a DSL line's type argument is not a field ------------------------------------------------
# `attribute :retries, :integer` names the field retries; `integer` is its type and has a use on
# every typed line in the repo.
typed=$(printf '%s\n' '--- a/app/forms/signup_form.rb' '+++ b/app/forms/signup_form.rb' '@@ -1,1 +1,2 @@' \
  ' class SignupForm' '+  attribute :retries, :integer, default: 0' \
  '--- a/db/migrate/003_add_note.rb' '+++ b/db/migrate/003_add_note.rb' '@@ -1,1 +1,2 @@' \
  ' create_table :notes do |t|' '+  t.column :body, :text' \
  | (cd "$shop" && bash "$trace_uses" -))
expect_contains "the attribute is a name" "name retries (field, app/forms/signup_form.rb)" "$typed"
expect_contains "the column is a name" "name body (field, db/migrate/003_add_note.rb)" "$typed"
expect_eq "a type argument is not a name" "" "$(printf '%s\n' "$typed" | grep -E '^name (integer|text) ' || true)"
serializer=$(printf '%s\n' '--- a/app/serializers/order_serializer.rb' '+++ b/app/serializers/order_serializer.rb' '@@ -1,1 +1,1 @@' \
  '-  attributes :total' '+  attributes :total, :currency' | (cd "$shop" && bash "$trace_uses" -))
expect_contains "every field an attributes list names is still a name" "name currency (field, app/serializers/order_serializer.rb)" "$serializer"

# --- the same line kept elsewhere (a fix left undone): text, any language -----------------------------
copies="$work_dir/copies"
mkdir -p "$copies"
git -C "$copies" init -q -b main
write "$copies/src/pages/Hero.tsx" <<'EOF'
const heroStyle = {
  minHeight: '100vh',
  display: 'flex',
  flag: true,
}
const empty = ''
EOF
write "$copies/src/pages/Cart.tsx" <<'EOF'
const cartStyle = {
  minHeight: "100vh",
}
EOF
write "$copies/src/pages/Account.tsx" <<'EOF'
const accountStyle = { minHeight:   '100vh', padding: 0 }
EOF
write "$copies/src/pages/Hero.test.tsx" <<'EOF'
const testStyle = {
  minHeight: '100vh',
}
EOF
write "$copies/lib/client.rb" <<'EOF'
class Client
  request_timeout = 30
  max_retries = 3
  url_prefix = "/api/v1/orders"
  seen = ''
  def ok
    return 0
  end
end
EOF
write "$copies/lib/sync.rb" <<'EOF'
class Sync
  request_timeout   = 30
  max_retries = 3
  url_prefix = '/api/v1/orders'
  def ok
    return 0
  end
end
EOF
write "$copies/lib/batch.rb" <<'EOF'
class Batch
  retries_before_giving_up = 9
  def ok
    return 0
  end
end
EOF
write "$copies/spec/batch_spec.rb" <<'EOF'
retries_before_giving_up = 9
EOF
git -C "$copies" add -A
git -C "$copies" -c user.email=t@example.com -c user.name=t commit -qm base
write "$copies/src/pages/Hero.tsx" <<'EOF'
const heroStyle = {
  minHeight: '100%',
  display: 'flex',
  flag: false,
}
const empty = 'x'
EOF
write "$copies/lib/client.rb" <<'EOF'
class Client
  request_timeout = 60
  max_retries = 5
  url_prefix = "/api/v2/orders"
  seen = 'y'
  def ok
    return 1
  end
end
EOF
write "$copies/lib/batch.rb" <<'EOF'
class Batch
  retries_before_giving_up = 2
  def ok
    return 1
  end
end
EOF
git -C "$copies" add -A
git -C "$copies" -c user.email=t@example.com -c user.name=t commit -qm change
git -C "$copies" diff HEAD~1 HEAD > "$work_dir/copies.diff"
copies_out=$(cd "$copies" && bash "$trace_uses" "$work_dir/copies.diff")
expect_contains "a viewport height kept on another page is a lead" "name minHeight: '100vh' (line, src/pages/Hero.tsx): 2 uses" "$copies_out"
expect_contains "the copy in another quote style is listed" "  src/pages/Cart.tsx:2:   minHeight: \"100vh\"," "$copies_out"
expect_contains "the copy with other spacing, inline in an object, is listed" "  src/pages/Account.tsx:1: const accountStyle = { minHeight:   '100vh', padding: 0 }" "$copies_out"
line_block=$(printf '%s\n' "$copies_out" | awk '/^name /{ in_block = index($0, "(line, ") > 0 } in_block')
expect_eq "the copy in a test file is not in the line's block" "" "$(printf '%s\n' "$line_block" | grep -F 'Hero.test.tsx' || true)"
expect_contains "a hard-coded timeout kept in another file is a lead" "name request_timeout = 30 (line, lib/client.rb): 1 uses" "$copies_out"
expect_contains "the timeout copy is listed with its own spacing" "  lib/sync.rb:2:   request_timeout   = 30" "$copies_out"
expect_contains "a retry count kept in another file is a lead" "name max_retries = 3 (line, lib/client.rb): 1 uses" "$copies_out"
expect_contains "a URL prefix kept in another file is a lead" "name url_prefix = '/api/v1/orders' (line, lib/client.rb): 1 uses" "$copies_out"
expect_contains "the prefix copy is listed in the other quote style" "  lib/sync.rb:4:   url_prefix = '/api/v1/orders'" "$copies_out"
expect_eq "a removed line is not its own use" "" "$(printf '%s\n' "$copies_out" | grep -E '^  (lib/client.rb:2|src/pages/Hero.tsx:2):' || true)"
# A copy kept in the same file moves up when the removed line above it goes: its new line number can equal the
# removed line's old one, and it is still a copy.
shifted="$work_dir/shifted"
mkdir -p "$shifted/lib"
write "$shifted/lib/client.rb" <<'EOF'
class Client
  request_timeout = 30
  retries = 1
  request_timeout   = 30
end
EOF
git -C "$shifted" init -q -b main
git -C "$shifted" add -A
git -C "$shifted" -c user.email=t@example.com -c user.name=t commit -qm base
write "$shifted/lib/client.rb" <<'EOF'
class Client
  request_timeout   = 30
end
EOF
git -C "$shifted" add -A
git -C "$shifted" -c user.email=t@example.com -c user.name=t commit -qm change
git -C "$shifted" diff HEAD~1 HEAD > "$work_dir/shifted.diff"
shifted_out=$(cd "$shifted" && bash "$trace_uses" "$work_dir/shifted.diff")
expect_contains "a copy that moved up to the removed line's old number is still a lead" "  lib/client.rb:2:   request_timeout   = 30" "$shifted_out"
expect_eq "a lone true is not traced" "" "$(printf '%s\n' "$copies_out" | grep -F 'name flag: true' || true)"
expect_eq "a lone '' is not traced" "" "$(printf '%s\n' "$copies_out" | grep -F "name const empty" || true)"
expect_eq "return 0 is not traced" "" "$(printf '%s\n' "$copies_out" | grep -F 'name return 0' || true)"
expect_eq "a copy only in a test file is not a lead" "" "$(printf '%s\n' "$copies_out" | grep -F 'retries_before_giving_up' || true)"
expect_eq "every lead is a use line the verdict check reads" "$(printf '%s\n' "$copies_out" | grep -c '(line, ')" "$(printf '%s\n' "$copies_out" | grep -c '^name .*(line, ')"

# A line with many copies is an idiom, not a lead.
idiom="$work_dir/idiom"
mkdir -p "$idiom"
git -C "$idiom" init -q -b main
for number in $(seq 1 22); do printf 'value_%s = compute_default_total()\n' "$number" > "$idiom/f$number.rb"; printf 'x = compute_default_total()\n' >> "$idiom/f$number.rb"; done
git -C "$idiom" add -A
git -C "$idiom" -c user.email=t@example.com -c user.name=t commit -qm base
printf 'x = compute_default_total(1)\n' > "$idiom/f1.rb"
git -C "$idiom" add -A
git -C "$idiom" -c user.email=t@example.com -c user.name=t commit -qm change
git -C "$idiom" diff HEAD~1 HEAD > "$work_dir/idiom.diff"
expect_eq "a removed line with more than 20 other copies is not a lead" "" "$(cd "$idiom" && bash "$trace_uses" "$work_dir/idiom.diff" | grep -F '(line, ' || true)"

# --- usage ------------------------------------------------------------------------------------
set +e
bash "$trace_uses" >/dev/null 2>&1; no_args=$?
(cd "$shop" && bash "$trace_uses" "$work_dir/missing.diff" >/dev/null 2>&1); missing=$?
(cd "$work_dir" && bash "$trace_uses" --symbols x >/dev/null 2>&1); outside=$?
(cd "$shop" && bash "$trace_uses" "$work_dir/change.diff" --also "$work_dir" >/dev/null 2>&1); bad_also=$?
set -e
expect_eq "no arguments: exit 2" 2 "$no_args"
expect_eq "unreadable diff: exit 2" 2 "$missing"
expect_eq "outside a repo: exit 2" 2 "$outside"
expect_eq "--also that is not a repo: exit 2" 2 "$bad_also"


# N1: a line that only gained a trailing comma is the old line unchanged, so it is not hunted for copies; a line
# whose text changed as well still is.
comma="$work_dir/comma"
mkdir -p "$comma"
git -C "$comma" init -q -b main
printf 'const a = {\n  readTimeoutMs: 30000\n}\n' > "$comma/a.ts"
printf 'const b = {\n  retryLimitCount: 5\n}\n' > "$comma/b.ts"
git -C "$comma" add -A
git -C "$comma" -c user.email=t@example.com -c user.name=t commit -qm base
printf 'const a = {\n  readTimeoutMs: 30000,\n  extraSetting: 1,\n}\n' > "$comma/a.ts"
printf 'const b = {\n  readTimeoutMs: 30000\n}\n' > "$comma/b.ts"
git -C "$comma" add -A
git -C "$comma" -c user.email=t@example.com -c user.name=t commit -qm comma
git -C "$comma" diff HEAD~1 HEAD > "$work_dir/comma.diff"
expect_eq "N1 a comma added after an old line is not hunted for copies" "" "$(cd "$comma" && bash "$trace_uses" "$work_dir/comma.diff" | grep -F '(line, ' || true)"
printf 'const a = {\n  readTimeoutMs: 45000,\n  extraSetting: 1,\n}\n' > "$comma/a.ts"
git -C "$comma" add -A
git -C "$comma" -c user.email=t@example.com -c user.name=t commit -qm changed
git -C "$comma" diff HEAD~1 HEAD > "$work_dir/comma-changed.diff"
expect_contains "N1 a line whose text changed as well as its comma is still hunted, and its other copy found" "(line, a.ts)" "$(cd "$comma" && bash "$trace_uses" "$work_dir/comma-changed.diff" | grep -F '(line, ' || true)"

finish

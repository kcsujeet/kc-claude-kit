# shellcheck shell=bash
# The clarity scan fixtures, written by scans.test.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture any-types
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/parse-payload.ts:1: const payload: any = JSON.parse(raw)
src/parse-payload.ts:2: const list = value as any
src/parse-payload.ts:3: const items: any[] = []
src/parse-payload.ts:4: const box = new Box<any>()
src/parse-payload.ts:9: function f(x:any) {}
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/parse-payload.ts b/src/parse-payload.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/parse-payload.ts
@@ -0,0 +1,9 @@
+const payload: any = JSON.parse(raw)
+const list = value as any
+const items: any[] = []
+const box = new Box<any>()
+const parsed: unknown = JSON.parse(raw)
+const company: Company = load()
+const anything: string = "x"
+const many = 3
+function f(x:any) {}
KC_FIXTURE_EOF

fixture as-casts
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/submission-field-row.tsx:1: const value = (maybeThing() ?? fallbackThing()) as Thing
src/submission-field-row.tsx:2: const id = raw as string
src/submission-field-row.tsx:3: const modes = ['a', 'b'] as const
src/submission-field-row.tsx:4: const widget = response as unknown as Widget
src/submission-field-row.tsx:10: const { url } = (await response.json()) as { url: string }
src/submission-field-row.tsx:11: const pair = point as [number, number]
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/submission-field-row.tsx b/src/submission-field-row.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/submission-field-row.tsx
@@ -0,0 +1,13 @@
+const value = (maybeThing() ?? fallbackThing()) as Thing
+const id = raw as string
+const modes = ['a', 'b'] as const
+const widget = response as unknown as Widget
+import { format as formatDate } from 'date-fns'
+const hasItems = items.length > 0
+class Canvas {}
+const alias = basis
+// this was fine
+const { url } = (await response.json()) as { url: string }
+const pair = point as [number, number]
+/** Restarts it, answering as the API leaves it. */
+ * the names it knows as types.
KC_FIXTURE_EOF

fixture conditional-spreads
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget-request.ts:1: const body = { name, ...(note ? { note } : {}) }
src/widget-request.ts:2: const params = { ...base, ...(isArchived && { archived: true }) }
src/widget-request.ts:3: const extra = hasOwner && { owner }
src/widget-request.ts:4: const options = isPaged ? { page, perPage } : {}
src/widget-request.ts:5: const rows = [...(showTotal ? [totalRow] : [])]
src/widget-request.ts:6: const widgets = [...(await loadWidgets())]
src/widget-request.ts:13: const editProps = mode === Mode.EDIT && { onEdit }
src/widget-panel.tsx:5:     <Widget {...props} {...(isEditable && { onEdit })} />
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-request.ts b/src/widget-request.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-request.ts
@@ -0,0 +1,13 @@
+const body = { name, ...(note ? { note } : {}) }
+const params = { ...base, ...(isArchived && { archived: true }) }
+const extra = hasOwner && { owner }
+const options = isPaged ? { page, perPage } : {}
+const rows = [...(showTotal ? [totalRow] : [])]
+const widgets = [...(await loadWidgets())]
+const merged = { ...base, ...extra }
+const isReady = isLoaded && hasItems
+const payload = { name, note: note || undefined }
+const label = isOn ? 'On' : 'Off'
+const equal = a === b
+const handler = () => onSave(widget)
+const editProps = mode === Mode.EDIT && { onEdit }
diff --git a/src/widget-panel.tsx b/src/widget-panel.tsx
index 2222222..3333333 100644
--- a/src/widget-panel.tsx
+++ b/src/widget-panel.tsx
@@ -4,3 +4,4 @@ export const WidgetPanel = () => {
   return (
-    <Widget {...props} />
+    <Widget {...props} {...(isEditable && { onEdit })} />
+    <Widget onEdit={isEditable ? onEdit : undefined} />
   )
KC_FIXTURE_EOF

fixture dense-expressions
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/checkout.ts:3: const names = items.filter(isPaid).map(toName).join(', ')
src/checkout.ts:4: const price = formatMoney(roundCents(convert(amount, rate)))
src/checkout.ts:8: return `${flagA ?? fallbackA()} ${format({ value: predicateB() ?? defaultB(), mode: MODE })}`
src/checkout.ts:10: const rows = Number(read(cell)) ? parse(read(cell), { strict: true }) : fallbackRows(cell)
src/checkout.ts:17: const config = JSON.parse(readFileSync(resolve(root, 'shop.json'), 'utf8'))
src/checkout.ts:24: const widget = parseWidget(body) as Widget ?? findWidgetDefaultsForTheShop
src/checkout.ts:25: /* c */ names = items.filter(a).map(b).join(c)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/checkout.ts b/src/checkout.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/checkout.ts
@@ -0,0 +1,25 @@
+const total = order.shop.owner.name
+const label = order.items.length
+const names = items.filter(isPaid).map(toName).join(', ')
+const price = formatMoney(roundCents(convert(amount, rate)))
+const city = order.shop.address.city
+const total = sum(items)
+const user = await loadUser(id)
+return `${flagA ?? fallbackA()} ${format({ value: predicateB() ?? defaultB(), mode: MODE })}`
+if (isPaid(order) && hasStock(item)) ship(order)
+const rows = Number(read(cell)) ? parse(read(cell), { strict: true }) : fallbackRows(cell)
+// items.filter(isPaid).map(toName).join(', ')
+const note = 'a.b().c().d()'
+const first = orders.find(isOpen)?.items
+const response = await client.get(url)
+export function formatTotal(order: Order, currency: string): string {
+import { formatMoney } from './money'
+const config = JSON.parse(readFileSync(resolve(root, 'shop.json'), 'utf8'))
+const x = a?.b?.c ?? 'none'
+const path = `${base}/${shop.id}/orders`
+const price = formatMoney(roundCents(amount))
+if (order.paid || order.shipped || order.refunded || order.cancelled || order.voided) return
+ * Use items.filter(a).map(b).join(c) to build it
+/* rows.filter(a).map(b).join(c) */
+const widget = parseWidget(body) as Widget ?? findWidgetDefaultsForTheShop
+/* c */ names = items.filter(a).map(b).join(c)
diff --git a/README.md b/README.md
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/README.md
@@ -0,0 +1,1 @@
+Use items.filter(a).map(b).join(c) to build it, then format(round(convert(x)))
KC_FIXTURE_EOF

fixture dense-expressions.python
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
shop/checkout.py:3: frame = df.groupby("shop").agg("total").reset_index()
shop/checkout.py:4: label = format_money(round_cents(convert(amount, rate)))
shop/checkout.py:12: result = fetch(url) or load_cached(url) or build_default(url, retries=3) or error_value(url)
shop/checkout.py:13: *rest, last = parse(read(cell), strict(x), build(g(h(y))))
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/shop/checkout.py b/shop/checkout.py
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/shop/checkout.py
@@ -0,0 +1,13 @@
+total = order.shop.owner.name
+names = ", ".join(item.name for item in items)
+frame = df.groupby("shop").agg("total").reset_index()
+label = format_money(round_cents(convert(amount, rate)))
+path = os.path.join(base, shop_id, "orders")
+# frame = df.groupby("shop").agg("total").reset_index()
+from shop.money import format_money
+with open(path) as handle:
+def total(order, currency=default_currency()):
+total = sum(item.price for item in items if item.paid)
+text = f"{order.shop.name}"
+result = fetch(url) or load_cached(url) or build_default(url, retries=3) or error_value(url)
+*rest, last = parse(read(cell), strict(x), build(g(h(y))))
KC_FIXTURE_EOF

fixture dense-expressions.ruby
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
app/checkout.rb:2: names = items.select(&:paid?).map(&:name).join(', ')
app/checkout.rb:3: label = format_money(round_cents(convert(amount, rate)))
app/checkout.rb:8: city = order.shop.address&.city || default_city(order, shop, fallback_shop_lookup(order))
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/app/checkout.rb b/app/checkout.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/app/checkout.rb
@@ -0,0 +1,13 @@
+total = order.shop.owner.name
+names = items.select(&:paid?).map(&:name).join(', ')
+label = format_money(round_cents(convert(amount, rate)))
+total = order.items.sum(&:price)
+ids = orders.map { |o| o.id }.uniq
+# items.select(&:paid?).map(&:name).join(', ')
+label = "#{item.name.strip.downcase}"
+city = order.shop.address&.city || default_city(order, shop, fallback_shop_lookup(order))
+def total(order, currency = default_currency(shop))
+if paid?(order) && stock?(item)
+require 'json'
+total = items.sum { |item| item.price * item.quantity }
+@widgets_by_shop[shop.id] ||= load_widgets(shop, archived: false, sort_by: sort_key(shop))
KC_FIXTURE_EOF

fixture dense-expressions.tests
write_file -e 'expected.txt'
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/checkout.test.ts b/src/checkout.test.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/checkout.test.ts
@@ -0,0 +1,2 @@
+const order = buildOrder().withItem(buildItem()).withItem(buildItem()).paid()
+expect(screen.getByRole('button', { name: format(money(total)) })).toBeVisible()
diff --git a/spec/checkout_spec.rb b/spec/checkout_spec.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/spec/checkout_spec.rb
@@ -0,0 +1,1 @@
+order = create(:order, items: build_list(:item, 3, price: price_for(currency(:usd))))
KC_FIXTURE_EOF

fixture non-null-assertions
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget-label.ts:1: const label = widget!.label
src/widget-label.ts:2: const first = items.at(0)!
src/widget-label.ts:3: const item = rows[0]!;
src/widget-label.ts:4: call(value!, other)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-label.ts b/src/widget-label.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-label.ts
@@ -0,0 +1,9 @@
+const label = widget!.label
+const first = items.at(0)!
+const item = rows[0]!;
+call(value!, other)
+if (a != b) return
+if (a !== b) return
+if (!ready) return
+const shout = 'hi!'
+const ok = !isEmpty(list)
KC_FIXTURE_EOF

fixture numeric-literals
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/order-sync.ts:3: setTimeout(syncOrders, 3000)
src/order-sync.ts:4: const expiresAt = periodEnd - 86_400
src/order-sync.ts:11: if (orders.length > 2) splitOrders(orders)
scripts/sync.sh:2: sleep 5
scripts/sync.sh:3: [ "$#" -ge 2 ] || exit 2
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/order-sync.ts b/src/order-sync.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/order-sync.ts
@@ -0,0 +1,13 @@
+export const SYNC_TIMEOUT_MS = 5000
+const retries: number = 3
+setTimeout(syncOrders, 3000)
+const expiresAt = periodEnd - 86_400
+const ratio = 0.5
+const first = orders[0]
+const total = count + 1
+// wait 30 seconds before the next sync
+const className = 'p-4 text-2xl w-[52px]'
+const VERSION = '1.4.4'
+if (orders.length > 2) splitOrders(orders)
+const width = '16px'
+expect(orders).toHaveLength(3)
diff --git a/scripts/sync.sh b/scripts/sync.sh
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/scripts/sync.sh
@@ -0,0 +1,4 @@
+update_interval_seconds=600
+sleep 5
+[ "$#" -ge 2 ] || exit 2
+# retry 3 times
diff --git a/docs/sync.md b/docs/sync.md
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/docs/sync.md
@@ -0,0 +1 @@
+Orders sync every 10 minutes.
KC_FIXTURE_EOF

fixture ternaries
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/some-label.ts:1: const label = isOn ? 'On' : 'Off'
src/some-label.ts:9: const mixed = (opts?: Options) => opts ? 1 : 2
src/some-label.ts:12: const re = /colou?r/
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/some-label.ts b/src/some-label.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/some-label.ts
@@ -0,0 +1,12 @@
+const label = isOn ? 'On' : 'Off'
+const name = user?.profile?.name
+const fallback = name ?? defaultName
+type Props = { title?: string; onClose?: () => void }
+const next = isOn
+  ? [...items, item]
+  : items.filter((entry) => entry !== item)
+const size = compact ?
+const mixed = (opts?: Options) => opts ? 1 : 2
+const first = list?.[0]
+count ??= 0
+const re = /colou?r/
KC_FIXTURE_EOF

fixture thin-wrappers
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
app/models/cart.rb:2:   def empty? [thin wrapper: one property read]
app/models/cart.rb:5:   def owner_name [thin wrapper: one property read]
app/models/cart.rb:11:   def find_item(id, scope) [thin wrapper: a call passing its arguments straight through]
app/models/cart.rb:14:   def discounted? = discount > 0 [thin wrapper: one comparison]
src/is-active.ts:2: export const isActive = (account: Account) => account.state === 'active' [thin wrapper: one comparison; the file holds only this function]
src/orders.ts:1: export const isPaid = (order: Order) => order.status === 'paid' [thin wrapper: one comparison]
src/orders.ts:2: export const shopName = (shop: Shop): string => shop.profile.name [thin wrapper: one property read]
src/orders.ts:3: export const loadOrder = async (id: string, opts: Opts) => { [thin wrapper: a call passing its arguments straight through]
src/orders.ts:6: export function isSmall(qty: number) { [thin wrapper: one comparison]
src/orders.ts:11: export const defaultQty = (order: Order) => order.qty ?? 1 [thin wrapper: plain reads and checks joined by and, or, ??]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/app/models/cart.rb b/app/models/cart.rb
new file mode 100644
index 0000000..cbaf6df
--- /dev/null
+++ b/app/models/cart.rb
@@ -0,0 +1,16 @@
+class Cart
+  def empty?
+    items.empty?
+  end
+  def owner_name
+    owner.name
+  end
+  def total_with_tax(rate)
+    subtotal * (1 + rate)
+  end
+  def find_item(id, scope)
+    lookup_item(id, scope)
+  end
+  def discounted? = discount > 0
+  def gift_label(name) = "Gift for #{name}"
+end
diff --git a/src/is-active.ts b/src/is-active.ts
new file mode 100644
index 0000000..ea503bd
--- /dev/null
+++ b/src/is-active.ts
@@ -0,0 +1,2 @@
+import { Account } from './account'
+export const isActive = (account: Account) => account.state === 'active'
diff --git a/src/orders.test.ts b/src/orders.test.ts
new file mode 100644
index 0000000..7c721d0
--- /dev/null
+++ b/src/orders.test.ts
@@ -0,0 +1 @@
+const isPaid = (order: Order) => order.status === 'paid'
diff --git a/src/orders.ts b/src/orders.ts
new file mode 100644
index 0000000..819979e
--- /dev/null
+++ b/src/orders.ts
@@ -0,0 +1,12 @@
+export const isPaid = (order: Order) => order.status === 'paid'
+export const shopName = (shop: Shop): string => shop.profile.name
+export const loadOrder = async (id: string, opts: Opts) => {
+  return await fetchOrder(id, opts)
+}
+export function isSmall(qty: number) {
+  return qty < 3
+}
+export const orderTotal = (order: Order) => order.lines.reduce((sum, line) => sum + line.price, 0)
+export const formatPrice = (cents: number) => `$${(cents / 100).toFixed(2)}`
+export const defaultQty = (order: Order) => order.qty ?? 1
+export const loadAll = (id: string) => fetchOrder(id, { include: 'lines' })
KC_FIXTURE_EOF

fixture thin-wrappers.joined
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
app/models/invoice.rb:2:   def overdue?(today) [thin wrapper: plain reads and checks joined by and, or, ??]
app/models/invoice.rb:8:   def settled? [thin wrapper: plain reads and checks joined by and, or, ??]
src/orders.ts:1: export const isShippable = (order: Order, enabled: boolean) => [thin wrapper: plain reads and checks joined by and, or, ??]
src/orders.ts:3: export const canRefund = (order: Order) => order.paid && !order.refunded [thin wrapper: plain reads and checks joined by and, or, ??]
src/orders.ts:4: export const hasNote = (order: Order) => (order.note ?? '') !== '' || order.flagged [thin wrapper: plain reads and checks joined by and, or, ??]
src/storefronts.ts:1: export function isOpen(storefront: Storefront, hour: number) { [thin wrapper: plain reads and checks joined by and, or, ??]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/app/models/invoice.rb b/app/models/invoice.rb
new file mode 100644
--- /dev/null
+++ b/app/models/invoice.rb
@@ -0,0 +1,11 @@
+class Invoice
+  def overdue?(today)
+    due_on < today and not paid
+  end
+  def late_fee(today)
+    (today - due_on) * 5 if overdue?(today)
+  end
+  def settled?
+    paid or written_off
+  end
+end
diff --git a/src/orders.ts b/src/orders.ts
new file mode 100644
--- /dev/null
+++ b/src/orders.ts
@@ -0,0 +1,6 @@
+export const isShippable = (order: Order, enabled: boolean) =>
+  enabled && order.status === 'paid'
+export const canRefund = (order: Order) => order.paid && !order.refunded
+export const hasNote = (order: Order) => (order.note ?? '') !== '' || order.flagged
+export const total = (order: Order) => order.subtotal + order.tax
+export const label = (order: Order) => order.paid && `Paid ${order.id}`
diff --git a/src/storefronts.ts b/src/storefronts.ts
new file mode 100644
--- /dev/null
+++ b/src/storefronts.ts
@@ -0,0 +1,6 @@
+export function isOpen(storefront: Storefront, hour: number) {
+  return storefront.active && hour >= storefront.opensAt && hour < storefront.closesAt
+}
+export function openLabel(storefront: Storefront) {
+  return storefront.active ? 'Open' : 'Closed'
+}
diff --git a/src/refunds.ts b/src/refunds.ts
--- a/src/refunds.ts
+++ b/src/refunds.ts
@@ -1,2 +1,4 @@
+export const canRetry = (refund: Refund) =>
   legacyRetry(refund)
+  refund.attempts < 3 && refund.open
 export const x = 1
KC_FIXTURE_EOF
fixture thin-wrappers.touched
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/is-ready.ts:2: export const isReady = (account: Account) => account.state === 'ready' [thin wrapper: one comparison; the file holds only this function]
src/mixed.ts:1: export const isLate = (shipment: Shipment) => shipment.state === 'overdue' [thin wrapper: one comparison]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/is-ready.ts b/src/is-ready.ts
index 126cbfc..e8e6af6 100644
--- a/src/is-ready.ts
+++ b/src/is-ready.ts
@@ -1,2 +1,2 @@
 import { Account } from './account'
-export const isReady = (account: Account) => account.state === 'pending'
+export const isReady = (account: Account) => account.state === 'ready'
diff --git a/src/mixed.ts b/src/mixed.ts
index 2922684..5a39f48 100644
--- a/src/mixed.ts
+++ b/src/mixed.ts
@@ -1,2 +1,2 @@
-export const isLate = (shipment: Shipment) => shipment.state === 'late'
+export const isLate = (shipment: Shipment) => shipment.state === 'overdue'
 export const lateFee = (shipment: Shipment) => shipment.days * 5
KC_FIXTURE_EOF
write_file 'repo/src/is-ready.ts' <<'KC_FIXTURE_EOF'
import { Account } from './account'
export const isReady = (account: Account) => account.state === 'ready'
KC_FIXTURE_EOF
write_file 'repo/src/mixed.ts' <<'KC_FIXTURE_EOF'
export const isLate = (shipment: Shipment) => shipment.state === 'overdue'
export const lateFee = (shipment: Shipment) => shipment.days * 5
KC_FIXTURE_EOF

# Raw style values in UI code: hex, rgb and hsl colours and px or bare font sizes are hits; a token, a
# theme file, a comment, a test file, an issue number and an HTML entity are not.
fixture raw-style-values
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/storefront/OrderBadge.tsx:2:   <span style={{ color: '#6b7280', fontSize: 13 }}>{label}</span>
src/storefront/OrderBadge.tsx:3:   <p style={{ fontSize: '12px' }}>{note}</p>
src/storefront/OrderBadge.tsx:4:   <div style={{ background: 'rgba(0, 0, 0, 0.4)' }} />
src/storefront/order-badge.css:1: .badge { font-size: 14px; }
src/storefront/order-badge.css:2: .badge--paid { border-color: #0a0; }
src/storefront/order-badge.css:3: .badge--late { color: hsl(10, 80%, 40%); }
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/storefront/OrderBadge.tsx b/src/storefront/OrderBadge.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/storefront/OrderBadge.tsx
@@ -0,0 +1,8 @@
+export const OrderBadge = ({ label, note }: Props) => (
+  <span style={{ color: '#6b7280', fontSize: 13 }}>{label}</span>
+  <p style={{ fontSize: '12px' }}>{note}</p>
+  <div style={{ background: 'rgba(0, 0, 0, 0.4)' }} />
+  <span style={{ color: theme.palette.text.secondary, fontSize: theme.typography.caption.fontSize }} />
+  // was #6b7280 before the theme
+  <a href="/orders#123">Order ABC-1</a>
+)
diff --git a/src/storefront/order-badge.css b/src/storefront/order-badge.css
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/storefront/order-badge.css
@@ -0,0 +1,5 @@
+.badge { font-size: 14px; }
+.badge--paid { border-color: #0a0; }
+.badge--late { color: hsl(10, 80%, 40%); }
+.badge--ok { color: var(--colour-success); font-size: var(--font-small); }
+.badge::after { content: '&#183;'; }
diff --git a/src/theme/tokens.ts b/src/theme/tokens.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/theme/tokens.ts
@@ -0,0 +1,2 @@
+export const textSecondary = '#6b7280'
+export const captionSize = 13
diff --git a/src/storefront/OrderBadge.test.tsx b/src/storefront/OrderBadge.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/storefront/OrderBadge.test.tsx
@@ -0,0 +1 @@
+expect(badge).toHaveStyle({ color: '#6b7280' })
KC_FIXTURE_EOF

fixture multi-line-ternaries
write_file repo/src/price.ts <<'FILE'
const price = isOpen
  ? total
  : 0
const label = isOpen ?
  'open' :
  'closed'
const short = isOpen ? 1 : 0
type Value<T> = T extends string
  ? string
  : number
const tax = isOpen
  ? total
  : 0
const options = {
  total:
    amount,
}
switch (kind) {
  case 'a':
    break
}
const name = order
  ?.name
  ?? 'none'
// is it paid ?
interface Order {
  note?:
    string
}
FILE
write_file repo/app/price.rb <<'FILE'
price = open? ?
  total :
  0
order = {
  note: :none
}
FILE
write_file repo/bin/price.sh <<'FILE'
: ${PRICE:=1}
FILE
write_file input.diff <<'DIFF'
diff --git a/src/price.ts b/src/price.ts
new file mode 100644
--- /dev/null
+++ b/src/price.ts
@@ -0,0 +1,29 @@
+const price = isOpen
+  ? total
+  : 0
+const label = isOpen ?
+  'open' :
+  'closed'
+const short = isOpen ? 1 : 0
+type Value<T> = T extends string
+  ? string
+  : number
+const tax = isOpen
+  ? total
+  : 0
+const options = {
+  total:
+    amount,
+}
+switch (kind) {
+  case 'a':
+    break
+}
+const name = order
+  ?.name
+  ?? 'none'
+// is it paid ?
+interface Order {
+  note?:
+    string
+}
diff --git a/app/price.rb b/app/price.rb
new file mode 100644
--- /dev/null
+++ b/app/price.rb
@@ -0,0 +1,6 @@
+price = open? ?
+  total :
+  0
+order = {
+  note: :none
+}
diff --git a/bin/price.sh b/bin/price.sh
new file mode 100644
--- /dev/null
+++ b/bin/price.sh
@@ -0,0 +1,1 @@
+: ${PRICE:=1}
DIFF
write_file expected.txt <<'OUT'
src/price.ts:2:   ? total
src/price.ts:3:   : 0
src/price.ts:4: const label = isOpen ?
src/price.ts:5:   'open' :
src/price.ts:12:   ? total
src/price.ts:13:   : 0
app/price.rb:1: price = open? ?
app/price.rb:2:   total :
OUT

fixture multi-line-ternaries.context
write_file input.diff <<'DIFF'
diff --git a/src/price.ts b/src/price.ts
--- a/src/price.ts
+++ b/src/price.ts
@@ -1,3 +1,4 @@
 const price = isOpen
   ? total
   : 0
+const tax = 1
DIFF
write_file -e expected.txt </dev/null

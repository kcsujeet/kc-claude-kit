# shellcheck shell=bash
# The naming sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture and-or-chains
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget-form.tsx:11: const canSubmit = form.featureEnabled && form.count > 0 && form.status !== Status.LOCKED
src/widget-form.tsx:41:   if (!a ||
src/widget-form.tsx:42:     !b ||
src/widget-list.tsx:2:   <div>{editMode && <Editor />}</div>
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-form.tsx b/src/widget-form.tsx
index 1111111..2222222 100644
--- a/src/widget-form.tsx
+++ b/src/widget-form.tsx
@@ -10,3 +10,5 @@
 const form = useWidgetForm()
-const canSubmit = form.valid
+const canSubmit = form.featureEnabled && form.count > 0 && form.status !== Status.LOCKED
+const label = name ?? fallbackName
+const next = current?.child
 return canSubmit
@@ -40,2 +40,6 @@
 if (ready) {
+  if (!a ||
+    !b ||
+    a.index === b.index) return
+  const mask = flags | EXTRA_FLAG
 }
diff --git a/src/widget-list.tsx b/src/widget-list.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-list.tsx
@@ -0,0 +1,3 @@
+export const WidgetList = ({ editMode }: Props) => (
+  <div>{editMode && <Editor />}</div>
+)
KC_FIXTURE_EOF

fixture and-or-chains.inline-comparisons
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
app/models/shipment.rb:2:   shipment.state == 'late' ? 'warn' : 'ok'
app/models/shipment.rb:5:   deliver(shipment.carrier != :none)
src/cart-badge.tsx:2:   const label = order.status === 'paid' ? 'Paid' : 'Open'
src/cart-badge.tsx:4:   setActive(tab !== 'home')
src/cart-badge.tsx:5:   track(order.id, order.kind === OrderKind.GIFT)
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/app/models/shipment.rb b/app/models/shipment.rb
new file mode 100644
index 0000000..2bd2e9c
--- /dev/null
+++ b/app/models/shipment.rb
@@ -0,0 +1,7 @@
+def badge(shipment)
+  shipment.state == 'late' ? 'warn' : 'ok'
+end
+def notify(shipment)
+  deliver(shipment.carrier != :none)
+  deliver_later(shipment) if shipment.state == 'late'
+end
diff --git a/src/cart-badge.tsx b/src/cart-badge.tsx
new file mode 100644
index 0000000..0b48811
--- /dev/null
+++ b/src/cart-badge.tsx
@@ -0,0 +1,10 @@
+export const CartBadge = ({ order, tab }: Props) => {
+  const label = order.status === 'paid' ? 'Paid' : 'Open'
+  const tone = order.total > 0 ? 'info' : 'muted'
+  setActive(tab !== 'home')
+  track(order.id, order.kind === OrderKind.GIFT)
+  if (order.status === 'paid') return null
+  const paid = orders.filter((o) => o.status === 'paid')
+  const isGift = order.kind === OrderKind.GIFT
+  return label
+}
KC_FIXTURE_EOF

fixture bare-word-declarations
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
scripts/sync-orders.sh:1: data=$(cat orders.json)
scripts/sync-orders.sh:2: local count=0
scripts/sync-orders.sh:3: readonly -a stores=(one two)
scripts/sync-orders.sh:4: order_total() {
scripts/sync-orders.sh:5: function fail {
scripts/sync-orders.sh:6: for store in "${stores[@]}"; do
src/use-retention-policy.ts:1: const check = <A extends unknown[], R>(action: (...args: A) => R) => action
src/use-retention-policy.ts:2: let guard = false
src/use-retention-policy.ts:3: export const checkRetentionPolicy = () => true
src/use-retention-policy.ts:4: function run() {}
src/use-retention-policy.ts:7: return { value }
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/use-retention-policy.ts b/src/use-retention-policy.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/use-retention-policy.ts
@@ -0,0 +1,9 @@
+const check = <A extends unknown[], R>(action: (...args: A) => R) => action
+let guard = false
+export const checkRetentionPolicy = () => true
+function run() {}
+const RETRY_DELAY_MS = 3000
+const Widget = () => null
+return { value }
+// a constant is declared below
+const [first, second] = pair
diff --git a/scripts/sync-orders.sh b/scripts/sync-orders.sh
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/scripts/sync-orders.sh
@@ -0,0 +1,9 @@
+data=$(cat orders.json)
+local count=0
+readonly -a stores=(one two)
+order_total() {
+function fail {
+for store in "${stores[@]}"; do
+export PATH="$HOME/bin:$PATH"
+echo "count=$count"
+  if [ "$count" -gt 0 ]; then
KC_FIXTURE_EOF

fixture file-name-collisions
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/features/gadgets/helpers.ts:1: helpers.ts shared with 1 other file(s): src/helpers.ts
src/features/widgets/components/header.tsx:1: header.tsx shared with 1 other file(s): src/layout/header.tsx
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/features/widgets/components/header.tsx b/src/features/widgets/components/header.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/features/widgets/components/header.tsx
@@ -0,0 +1,1 @@
+export const Header = () => null
diff --git a/src/features/widgets/widget-list-header.tsx b/src/features/widgets/widget-list-header.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/features/widgets/widget-list-header.tsx
@@ -0,0 +1,1 @@
+export const WidgetListHeader = () => null
diff --git a/src/helpers.ts b/src/helpers.ts
index 1111111..2222222 100644
--- a/src/helpers.ts
+++ b/src/helpers.ts
@@ -1,1 +1,2 @@
 export const a = 1
+export const b = 2
KC_FIXTURE_EOF
write_file 'untracked.txt' <<'KC_FIXTURE_EOF'
src/features/gadgets/helpers.ts
KC_FIXTURE_EOF
write_file 'repo/src/helpers.ts' <<'KC_FIXTURE_EOF'
export const a = 1
export const b = 2
KC_FIXTURE_EOF
write_file 'repo/src/features/gadgets/helpers.ts' <<'KC_FIXTURE_EOF'
export const gadgetHelper = 1
KC_FIXTURE_EOF
write_file 'repo/src/features/widgets/widget-list-header.tsx' <<'KC_FIXTURE_EOF'
export const WidgetListHeader = () => null
KC_FIXTURE_EOF
write_file 'repo/src/features/widgets/components/header.tsx' <<'KC_FIXTURE_EOF'
export const Header = () => null
KC_FIXTURE_EOF
write_file 'repo/src/layout/header.tsx' <<'KC_FIXTURE_EOF'
export const LayoutHeader = () => null
KC_FIXTURE_EOF

fixture near-synonym-names
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/orders/OrderStatusBanner.tsx:3:   const isAwaitingPayment = order.status === Status.AWAITING_PAYMENT
src/orders/OrderStatusBanner.tsx:4:   const hasFailedPayment = order.paymentReason === Reason.PAYMENT_FAILED
src/orders/OrderStatusBanner.tsx:5:   const hasPaymentError = isAwaitingPayment && hasFailedPayment
app/refunds/refund_state.py:2:     has_failed_refund = refund.failed
app/refunds/refund_state.py:3:     is_refund_open = refund.open
app/refunds/refund_state.py:4:     is_open = refund.open
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/orders/OrderStatusBanner.tsx b/src/orders/OrderStatusBanner.tsx
new file mode 100644
--- /dev/null
+++ b/src/orders/OrderStatusBanner.tsx
@@ -0,0 +1,8 @@
+export const OrderStatusBanner = ({ order }: Props) => {
+  const isShipping = order.status === Status.SHIPPING
+  const isAwaitingPayment = order.status === Status.AWAITING_PAYMENT
+  const hasFailedPayment = order.paymentReason === Reason.PAYMENT_FAILED
+  const hasPaymentError = isAwaitingPayment && hasFailedPayment
+  const canCancel = order.cancellable
+  return <Banner error={hasPaymentError} shipping={isShipping} />
+}
diff --git a/app/refunds/refund_state.py b/app/refunds/refund_state.py
new file mode 100644
--- /dev/null
+++ b/app/refunds/refund_state.py
@@ -0,0 +1,5 @@
+def refund_state(refund):
+    has_failed_refund = refund.failed
+    is_refund_open = refund.open
+    is_open = refund.open
+    return has_failed_refund
KC_FIXTURE_EOF

fixture unverbed-functions
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
scripts/sync-orders.sh:1: order_total() {
scripts/sync-orders.sh:5: function shop_name() {
scripts/sync-orders.sh:6: usage() {
src/widget-utils.ts:1: export const sameOwner = (a: Widget, b: Widget) => a.ownerId === b.ownerId
src/widget-utils.ts:2: export const itemLabel = (item: Item) => item.name
src/widget-utils.ts:5: const widgetKey = async (widget) => widget.id
src/widget-utils.ts:6: const total = (() => { return 3 })()
src/widget-utils.ts:7: function selection(ids: string[]) {}
src/widget-utils.ts:11: const check = () => true
src/widget-utils.ts:13: const doubled = value => value * 2
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-utils.ts b/src/widget-utils.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-utils.ts
@@ -0,0 +1,13 @@
+export const sameOwner = (a: Widget, b: Widget) => a.ownerId === b.ownerId
+export const itemLabel = (item: Item) => item.name
+export const isSameOwner = (a: Widget, b: Widget) => a.ownerId === b.ownerId
+export const getItemLabel = (item: Item) => item.name
+const widgetKey = async (widget) => widget.id
+const total = (() => { return 3 })()
+function selection(ids: string[]) {}
+function toggleSelection(ids: string[]) {}
+const useWidgets = () => []
+const WidgetCard = () => null
+const check = () => true
+const count = items.length
+const doubled = value => value * 2
diff --git a/scripts/sync-orders.sh b/scripts/sync-orders.sh
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/scripts/sync-orders.sh
@@ -0,0 +1,7 @@
+order_total() {
+is_full_sha() {
+print_env_line() {
+function fail {
+function shop_name() {
+usage() {
+  local total=1
KC_FIXTURE_EOF

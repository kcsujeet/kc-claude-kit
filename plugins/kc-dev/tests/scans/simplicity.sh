# shellcheck shell=bash
# The simplicity scan fixtures, written by scans.test.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture existing-matches
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/checkout/summary.ts:2: isPaidOrder also at isOrderPaid (src/orders/orderStatus.ts:1)
src/checkout/summary.ts:2: field status compared with 'paid' also at src/orders/orderStatus.ts:1
src/checkout/summary.ts:3: regex /^[^\s@]+@[^\s@]+$/ also at src/customers/email.ts:1
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/checkout/summary.ts b/src/checkout/summary.ts
new file mode 100644
--- /dev/null
+++ b/src/checkout/summary.ts
@@ -0,0 +1,5 @@
+import type { Order } from './order'
+const isPaidOrder = (order: Order) => order.status === 'paid'
+const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+$/
+export const describeOrder = (order: Order) => (isPaidOrder(order) ? 'Paid' : 'Due')
+export const countLines = (order: Order) => order.lines.length
diff --git a/src/checkout/summary.test.ts b/src/checkout/summary.test.ts
new file mode 100644
--- /dev/null
+++ b/src/checkout/summary.test.ts
@@ -0,0 +1,2 @@
+const isPaidOrderFixture = { status: 'paid' }
+expect(order.status === 'paid').toBe(true)
KC_FIXTURE_EOF
write_file 'repo/src/checkout/summary.test.ts' <<'KC_FIXTURE_EOF'
const isPaidOrderFixture = { status: 'paid' }
expect(order.status === 'paid').toBe(true)
KC_FIXTURE_EOF
write_file 'repo/src/checkout/summary.ts' <<'KC_FIXTURE_EOF'
import type { Order } from './order'
const isPaidOrder = (order: Order) => order.status === 'paid'
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+$/
export const describeOrder = (order: Order) => (isPaidOrder(order) ? 'Paid' : 'Due')
export const countLines = (order: Order) => order.lines.length
KC_FIXTURE_EOF
write_file 'repo/src/customers/email.ts' <<'KC_FIXTURE_EOF'
export const isValidEmail = (value: string) => /^[^\s@]+@[^\s@]+$/.test(value)
import { thing } from '@shop/very-long-package/path'
KC_FIXTURE_EOF
write_file 'repo/src/orders/orderStatus.ts' <<'KC_FIXTURE_EOF'
export const isOrderPaid = (order: Order) => order.status === 'paid'
export const formatOrderTotal = (order: Order) => String(order.total)
KC_FIXTURE_EOF

fixture near-copies
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
tests/enableExpressShipping.ts:1: near copy of tests/enableGiftWrap.ts (3 of 5 lines)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/tests/enableExpressShipping.ts b/tests/enableExpressShipping.ts
new file mode 100644
--- /dev/null
+++ b/tests/enableExpressShipping.ts
@@ -0,0 +1,12 @@
+import { act } from 'test-lib'
+import useCartStore from '@/store/cart'
+
+/** Turns on express shipping for the test store. */
+export const enableExpressShipping = () => {
+  act(() => {
+    useStoreContext.getState().setSelectedStore(mockStore)
+    useCartStore.setState({
+      options: { expressShipping: [mockStore.id] }
+    })
+  })
+}
diff --git a/src/formatOrderNumber.ts b/src/formatOrderNumber.ts
new file mode 100644
--- /dev/null
+++ b/src/formatOrderNumber.ts
@@ -0,0 +1,3 @@
+export const formatOrderNumber = (order: Order) => {
+  return order.prefix + String(order.sequence).padStart(6, '0')
+}
KC_FIXTURE_EOF
write_file 'untracked.txt' <<'KC_FIXTURE_EOF'
tests/enableExpressShipping.ts
src/formatOrderNumber.ts
KC_FIXTURE_EOF
write_file 'repo/src/formatOrderNumber.ts' <<'KC_FIXTURE_EOF'
export const formatOrderNumber = (order: Order) => {
  return order.prefix + String(order.sequence).padStart(6, '0')
}
KC_FIXTURE_EOF
write_file 'repo/tests/enableExpressShipping.ts' <<'KC_FIXTURE_EOF'
import { act } from 'test-lib'
import useCartStore from '@/store/cart'

/** Turns on express shipping for the test store. */
export const enableExpressShipping = () => {
  act(() => {
    useStoreContext.getState().setSelectedStore(mockStore)
    useCartStore.setState({
      options: { expressShipping: [mockStore.id] }
    })
  })
}
KC_FIXTURE_EOF
write_file 'repo/tests/enableGiftWrap.ts' <<'KC_FIXTURE_EOF'
import { act } from 'test-lib'
import useCartStore from '@/store/cart'

/** Turns on gift wrapping for the test store. */
const enableGiftWrap = () => {
  act(() => {
    useStoreContext.getState().setSelectedStore(mockStore)
    useCartStore.setState({
      options: { giftWrap: [mockStore.id] }
    })
  })
}

export default enableGiftWrap
KC_FIXTURE_EOF

fixture no-precedent
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
config.yml:2: [no precedent: config-key timeout] timeout: 30
src/Card.spec.tsx:1: [no precedent: test-mock jest.spyOn] jest.spyOn(api, 'load')
src/Card.tsx:1: [no precedent: package dayjs] import dayjs from 'dayjs'
src/Card.tsx:4: [no precedent: unit cqw] const pad = { pt: '20cqw', height: '100dvh' }
src/Card.tsx:4: [no precedent: unit dvh] const pad = { pt: '20cqw', height: '100dvh' }
src/Card.tsx:6: [no precedent: global-api navigator.share] const share = (data: object) => navigator.share(data)
src/layout.css:1: [no precedent: css-prop container-type] .card { container-type: size; padding: 1rem; }
src/layout.css:2: [no precedent: at-rule @container] @container (min-width: 20px) { .card { width: 1px; } }
src/layout.css:2: [no precedent: css-prop width] @container (min-width: 20px) { .card { width: 1px; } }
src/report.py:1: [no precedent: package requests] import requests
src/Card.spec.tsx:1: [no precedent: file-name *.spec.tsx] Card.spec.tsx
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/config.yml b/config.yml
index f69399f..19d289e 100644
--- a/config.yml
+++ b/config.yml
@@ -1 +1,2 @@
 retries: 2
+timeout: 30
diff --git a/src/Card.spec.tsx b/src/Card.spec.tsx
new file mode 100644
index 0000000..b47e5b6
--- /dev/null
+++ b/src/Card.spec.tsx
@@ -0,0 +1,2 @@
+jest.spyOn(api, 'load')
+vi.mock('./api')
diff --git a/src/Card.tsx b/src/Card.tsx
new file mode 100644
index 0000000..bbc2c61
--- /dev/null
+++ b/src/Card.tsx
@@ -0,0 +1,7 @@
+import dayjs from 'dayjs'
+import { useState } from 'react'
+import { copy } from './useClipboard'
+const pad = { pt: '20cqw', height: '100dvh' }
+const spread = { top: '100vh', height: '100vh' }
+const share = (data: object) => navigator.share(data)
+const paste = (text: string) => navigator.clipboard.writeText(text)
diff --git a/src/layout.css b/src/layout.css
new file mode 100644
index 0000000..5b81bc1
--- /dev/null
+++ b/src/layout.css
@@ -0,0 +1,2 @@
+.card { container-type: size; padding: 1rem; }
+@container (min-width: 20px) { .card { width: 1px; } }
diff --git a/src/report.py b/src/report.py
new file mode 100644
index 0000000..070ac53
--- /dev/null
+++ b/src/report.py
@@ -0,0 +1,2 @@
+import requests
+import os
KC_FIXTURE_EOF
write_file 'repo/config.yml' <<'KC_FIXTURE_EOF'
retries: 2
timeout: 30
KC_FIXTURE_EOF
write_file 'repo/package.json' <<'KC_FIXTURE_EOF'
{
  "scripts": { "test": "vitest" }
}
KC_FIXTURE_EOF
write_file 'repo/src/Card.spec.tsx' <<'KC_FIXTURE_EOF'
jest.spyOn(api, 'load')
vi.mock('./api')
KC_FIXTURE_EOF
write_file 'repo/src/Card.tsx' <<'KC_FIXTURE_EOF'
import dayjs from 'dayjs'
import { useState } from 'react'
import { copy } from './useClipboard'
const pad = { pt: '20cqw', height: '100dvh' }
const spread = { top: '100vh', height: '100vh' }
const share = (data: object) => navigator.share(data)
const paste = (text: string) => navigator.clipboard.writeText(text)
KC_FIXTURE_EOF
write_file 'repo/src/Cart.test.tsx' <<'KC_FIXTURE_EOF'
import { render } from '@testing-library/react'
vi.mock('./api')
KC_FIXTURE_EOF
write_file 'repo/src/layout.css' <<'KC_FIXTURE_EOF'
.card { container-type: size; padding: 1rem; }
@container (min-width: 20px) { .card { width: 1px; } }
KC_FIXTURE_EOF
write_file 'repo/src/legacy.py' <<'KC_FIXTURE_EOF'
import os
KC_FIXTURE_EOF
write_file 'repo/src/report.py' <<'KC_FIXTURE_EOF'
import requests
import os
KC_FIXTURE_EOF
write_file 'repo/src/styles.css' <<'KC_FIXTURE_EOF'
.page { height: 100vh; padding: 1rem; }
KC_FIXTURE_EOF
write_file 'repo/src/useClipboard.ts' <<'KC_FIXTURE_EOF'
import { useState } from 'react'
export const copy = (text: string) => navigator.clipboard.writeText(text)
KC_FIXTURE_EOF

fixture repeated-lines
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/cart/Cart.test.tsx:3: useCartStore.setState({ lines: [], couponCode: undefined }) (added 2 times)
src/cart/Cart.test.tsx:4: mockShippingRatesAPIData([standardRate]) (added 2 times)
src/cart/Cart.test.tsx:9: useCartStore.setState({ lines: [], couponCode: undefined }) (added 2 times)
src/checkout/Checkout.test.tsx:2: mockShippingRatesAPIData([standardRate]) (added 2 times)
src/orders/useOrderData.ts:1: // The storefront list has no selected shop, so the order's own shop is read. (added 3 times)
src/orders/useOrderData.ts:3: // The storefront list has no selected shop, so the order's own shop is read. (added 3 times)
src/orders/useOrderData.ts:5: // The storefront list has no selected shop, so the order's own shop is read. (added 3 times)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/cart/Cart.test.tsx b/src/cart/Cart.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/cart/Cart.test.tsx
@@ -0,0 +1,13 @@
+describe('cart', () => {
+  it('adds a line', async () => {
+    useCartStore.setState({ lines: [], couponCode: undefined })
+    mockShippingRatesAPIData([standardRate])
+    await user.click(screen.getByRole('button', { name: 'Add to cart' }))
+    expect(screen.getByText('1 item in your cart')).toBeInTheDocument()
+  })
+  it('removes a line', async () => {
+    useCartStore.setState({ lines: [], couponCode: undefined })
+    await user.click(screen.getByRole('button', { name: 'Add to cart' }))
+    expect(screen.getByText('1 item in your cart')).toBeInTheDocument()
+  })
+})
diff --git a/src/checkout/Checkout.test.tsx b/src/checkout/Checkout.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/checkout/Checkout.test.tsx
@@ -0,0 +1,5 @@
+  it('applies a coupon', () => {
+    mockShippingRatesAPIData([standardRate])
+    status: OrderStatus.PENDING_PAYMENT,
+    status: OrderStatus.PENDING_PAYMENT,
+  })
diff --git a/src/orders/useOrderData.ts b/src/orders/useOrderData.ts
new file mode 100644
--- /dev/null
+++ b/src/orders/useOrderData.ts
@@ -0,0 +1,8 @@
+// The storefront list has no selected shop, so the order's own shop is read.
+export const useOrderTotals = (order) => useTotals(order.shopId)
+// The storefront list has no selected shop, so the order's own shop is read.
+export const useOrderTaxes = (order) => useTaxes(order.shopId)
+// The storefront list has no selected shop, so the order's own shop is read.
+export const useOrderNotes = (order) => useNotes(order.shopId)
+const total = formatMoney(order.total, order.currency)
+const total2 = formatMoney(order.total, order.currency)
KC_FIXTURE_EOF
fixture same-field-types
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/orders/OrderForm.tsx:1: type OrderFormValues shares its fields with Order (src/orders/types.ts:1)
src/shop/settings.ts:1: type StorefrontDraft shares its fields with Storefront (src/orders/types.ts:8)
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/orders/OrderForm.tsx b/src/orders/OrderForm.tsx
new file mode 100644
--- /dev/null
+++ b/src/orders/OrderForm.tsx
@@ -0,0 +1,11 @@
+type OrderFormValues = {
+  status: OrderStatus
+  total: number
+  note?: string
+  lines: OrderLine[]
+}
+export type ShippingLabel = {
+  carrier: string
+  tracking: string
+  weight: number
+}
diff --git a/src/shop/settings.ts b/src/shop/settings.ts
new file mode 100644
--- /dev/null
+++ b/src/shop/settings.ts
@@ -0,0 +1,6 @@
+export interface StorefrontDraft {
+  name: string
+  opensAt: number
+  closesAt: number
+  timezone: string
+}
KC_FIXTURE_EOF
write_file 'repo/src/orders/types.ts' <<'KC_FIXTURE_EOF'
export interface Order {
  id: string
  status: OrderStatus
  total: number
  note?: string
  lines: OrderLine[]
}
export type Storefront = {
  id: string
  name: string
  opensAt: number
  closesAt: number
  address: {
    city: string
    zip: string
  }
}
export type Parcel = {
  carrier: string
  depth: number
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderForm.tsx' <<'KC_FIXTURE_EOF'
type OrderFormValues = {
  status: OrderStatus
  total: number
  note?: string
  lines: OrderLine[]
}
export type ShippingLabel = {
  carrier: string
  tracking: string
  weight: number
}
KC_FIXTURE_EOF
write_file 'repo/src/shop/settings.ts' <<'KC_FIXTURE_EOF'
export interface StorefrontDraft {
  name: string
  opensAt: number
  closesAt: number
  timezone: string
}
KC_FIXTURE_EOF
# At the limits: 3 of 4 fields shared (75%) is listed, 3 of 5 (60%) is not; a pair of types that both
# predate the diff is not listed.
fixture same-field-types.limits
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/parcels/forms.ts:1: type ParcelSize shares its fields with Parcel (src/parcels/types.ts:1)
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/parcels/forms.ts b/src/parcels/forms.ts
new file mode 100644
--- /dev/null
+++ b/src/parcels/forms.ts
@@ -0,0 +1,13 @@
+type ParcelSize = {
+  weight: number
+  width: number
+  height: number
+  note: string
+}
+type CarrierForm = {
+  code: string
+  label: string
+  region: string
+  priority: number
+  color: string
+}
KC_FIXTURE_EOF
write_file 'repo/src/parcels/forms.ts' <<'KC_FIXTURE_EOF'
type ParcelSize = {
  weight: number
  width: number
  height: number
  note: string
}
type CarrierForm = {
  code: string
  label: string
  region: string
  priority: number
  color: string
}
KC_FIXTURE_EOF
write_file 'repo/src/parcels/types.ts' <<'KC_FIXTURE_EOF'
type Parcel = {
  weight: number
  width: number
  height: number
  depth: number
}
type Carrier = {
  code: string
  label: string
  region: string
  active: boolean
}
type CarrierCopy = {
  code: string
  label: string
  region: string
  active: boolean
}
KC_FIXTURE_EOF

fixture unused-options
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/StatusBadge.tsx:3:   size?: 'small' | 'large' [no <StatusBadge> passes size]
src/fetchOrders.ts:3:   retries?: number [nothing passes retries]
src/useStorefronts.ts:2:   enabled?: boolean [nothing passes enabled]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/StatusBadge.tsx b/src/StatusBadge.tsx
new file mode 100644
--- /dev/null
+++ b/src/StatusBadge.tsx
@@ -0,0 +1,5 @@
+type StatusBadgeProps = {
+  status: OrderStatus
+  size?: 'small' | 'large'
+  tone?: 'muted'
+}
diff --git a/src/fetchOrders.ts b/src/fetchOrders.ts
new file mode 100644
--- /dev/null
+++ b/src/fetchOrders.ts
@@ -0,0 +1,4 @@
+type FetchOptions = {
+  shopId: string
+  retries?: number
+}
diff --git a/src/useStorefronts.ts b/src/useStorefronts.ts
new file mode 100644
--- /dev/null
+++ b/src/useStorefronts.ts
@@ -0,0 +1,3 @@
+type Options = {
+  enabled?: boolean
+}
KC_FIXTURE_EOF
write_file 'repo/src/StatusBadge.tsx' <<'KC_FIXTURE_EOF'
type StatusBadgeProps = {
  status: OrderStatus
  size?: 'small' | 'large'
  tone?: 'muted'
}
KC_FIXTURE_EOF
write_file 'repo/src/fetchOrders.ts' <<'KC_FIXTURE_EOF'
type FetchOptions = {
  shopId: string
  retries?: number
}
KC_FIXTURE_EOF
write_file 'repo/src/useStorefronts.ts' <<'KC_FIXTURE_EOF'
type Options = {
  enabled?: boolean
}
KC_FIXTURE_EOF
write_file 'repo/src/OrderRow.tsx' <<'KC_FIXTURE_EOF'
export const OrderRow = ({ order }: Props) => <StatusBadge status={order.status} tone="muted" />
KC_FIXTURE_EOF
write_file 'repo/src/orders.test.ts' <<'KC_FIXTURE_EOF'
fetchOrders({ shopId: 'ABC-1', retries: 2 })
KC_FIXTURE_EOF

# An option that non-test code passes by `name:` is not listed; a `?:` that is not a member's own
# (an optional parameter) is skipped.
fixture unused-options.passed
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/fetchConfig.ts:3:   retries?: number [nothing passes retries]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/fetchConfig.ts b/src/fetchConfig.ts
new file mode 100644
--- /dev/null
+++ b/src/fetchConfig.ts
@@ -0,0 +1,5 @@
+type FetchConfig = {
+  timeout?: number
+  retries?: number
+}
+export const pick = (value?: number) => value
KC_FIXTURE_EOF
write_file 'repo/src/fetchConfig.ts' <<'KC_FIXTURE_EOF'
type FetchConfig = {
  timeout?: number
  retries?: number
}
export const pick = (value?: number) => value
KC_FIXTURE_EOF
write_file 'repo/src/api.ts' <<'KC_FIXTURE_EOF'
export const loadShipments = () => fetchJson('/shipments', { timeout: 5 })
KC_FIXTURE_EOF

# A component's prop counts as passed only where that component's tag sets it (`layout:` in another
# object does not), by attribute or bare name, across a tag split over lines; a spread is named in the
# hit, not taken as passing.
fixture unused-options.component
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/ShipmentCard.tsx:4:   layout?: 'grid' | 'list' [no <ShipmentCard> passes layout, 1 spread props in]
src/ShipmentCard.tsx:5:   note?: string [no <ShipmentCard> passes note, 1 spread props in]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/ShipmentCard.tsx b/src/ShipmentCard.tsx
new file mode 100644
--- /dev/null
+++ b/src/ShipmentCard.tsx
@@ -0,0 +1,6 @@
+type ShipmentCardProps = {
+  shipment: Shipment
+  compact?: boolean
+  layout?: 'grid' | 'list'
+  note?: string
+}
KC_FIXTURE_EOF
write_file 'repo/src/ShipmentCard.tsx' <<'KC_FIXTURE_EOF'
type ShipmentCardProps = {
  shipment: Shipment
  compact?: boolean
  layout?: 'grid' | 'list'
  note?: string
}
KC_FIXTURE_EOF
write_file 'repo/src/ShipmentList.tsx' <<'KC_FIXTURE_EOF'
const listConfig = { layout: 'grid' }
export const ShipmentList = ({ shipments, ...rest }: Props) => (
  <>
    <ShipmentCard shipment={shipments[0]} compact />
    <ShipmentCard
      shipment={shipments[1]}
      {...rest}
    />
    <ShipmentCardHeader layout="list" />
  </>
)
KC_FIXTURE_EOF

# A repo root that is not a git work tree: no files to compare with, so nothing is listed.
fixture same-field-types.not-git
write_file -e 'expected.txt'
write_file -e 'not-git'
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/Invoice.ts b/src/Invoice.ts
new file mode 100644
--- /dev/null
+++ b/src/Invoice.ts
@@ -0,0 +1,5 @@
+type InvoiceLine = {
+  sku: string
+  quantity: number
+  unitPrice: number
+}
KC_FIXTURE_EOF
write_file 'repo/src/Invoice.ts' <<'KC_FIXTURE_EOF'
type InvoiceLine = {
  sku: string
  quantity: number
  unitPrice: number
}
KC_FIXTURE_EOF
write_file 'repo/src/Order.ts' <<'KC_FIXTURE_EOF'
type OrderLine = {
  sku: string
  quantity: number
  unitPrice: number
}
KC_FIXTURE_EOF

# A repo root that is not a git work tree: no code file is known, so every option is listed.
fixture unused-options.not-git
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/retry.ts:2:   attempts?: number [nothing passes attempts]
KC_FIXTURE_EOF
write_file 'not-git' <<'KC_FIXTURE_EOF'
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/retry.ts b/src/retry.ts
new file mode 100644
--- /dev/null
+++ b/src/retry.ts
@@ -0,0 +1,3 @@
+type RetryOptions = {
+  attempts?: number
+}
KC_FIXTURE_EOF
write_file 'repo/src/retry.ts' <<'KC_FIXTURE_EOF'
type RetryOptions = {
  attempts?: number
}
KC_FIXTURE_EOF
write_file 'repo/src/job.ts' <<'KC_FIXTURE_EOF'
export const runJob = () => retry(send, { attempts: 3 })
KC_FIXTURE_EOF



# A name the diff imports straight from a library that the repo reaches through a module of its own: a
# UI kit's switch the repo wraps, an HTTP library the repo wraps in a client instance, and a date
# function the repo wraps in a helper, in an import spread over lines, new or with one name added. Not
# listed: a name many files import directly (Box), one imported only by a page nothing imports (z), a
# name no module wraps (addDays), the wrapper the diff writes itself (http.ts), a type-only import
# (AxiosInstance), the repo's own workspace package (@shop/types), and a test file. A same-named
# wrapper (Tooltip.tsx) is found even when many files already import the raw one, by subpath too.
fixture wrapped-imports
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/calendar/DayHeader.tsx:1: import { [format from date-fns is reached through src/utils/dates.ts]
src/orders/OrderFlags.tsx:1: import { Badge, Chip } from '@mui/material' [Badge from @mui/material is reached through src/components/Badge/index.tsx]
src/orders/OrderFlags.tsx:1: import { Badge, Chip } from '@mui/material' [Chip from @mui/material is reached through src/components/Chip.tsx]
src/reports/HelpHint.tsx:1: import Tooltip from '@mui/material/Tooltip' [Tooltip from @mui/material is reached through src/components/Tooltip.tsx]
src/reports/exportCsv.ts:1: import axios from 'axios' [axios from axios is reached through src/lib/http.ts]
src/settings/NotifyToggle.tsx:2: import { Switch } from '@mui/material' [Switch from @mui/material is reached through src/components/inputs/Switch.tsx]
src/users/UserCard.tsx:1: import { [format from date-fns is reached through src/utils/dates.ts]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/orders/OrderFlags.tsx b/src/orders/OrderFlags.tsx
new file mode 100644
--- /dev/null
+++ b/src/orders/OrderFlags.tsx
@@ -0,0 +1,3 @@
+import { Badge, Chip } from '@mui/material'
+
+export const OrderFlags = () => <Badge><Chip label="new" /></Badge>
diff --git a/src/settings/NotifyToggle.stories.tsx b/src/settings/NotifyToggle.stories.tsx
new file mode 100644
--- /dev/null
+++ b/src/settings/NotifyToggle.stories.tsx
@@ -0,0 +1,3 @@
+import { Switch } from '@mui/material'
+
+export const Raw = () => <Switch />
diff --git a/src/users/UserCard.tsx b/src/users/UserCard.tsx
--- a/src/users/UserCard.tsx
+++ b/src/users/UserCard.tsx
@@ -1,0 +2,1 @@
+  format,
diff --git a/src/lib/http.ts b/src/lib/http.ts
new file mode 100644
--- /dev/null
+++ b/src/lib/http.ts
@@ -0,0 +1,3 @@
+import axios, { AxiosInstance } from 'axios'
+
+export const http = axios.create({ baseURL: '/api', withCredentials: true })
diff --git a/src/reports/HelpHint.tsx b/src/reports/HelpHint.tsx
new file mode 100644
--- /dev/null
+++ b/src/reports/HelpHint.tsx
@@ -0,0 +1,5 @@
+import Tooltip from '@mui/material/Tooltip'
+import type { AxiosInstance } from 'axios'
+import { Plan } from '@shop/types/plans'
+
+export const HelpHint = ({ plan }: { plan: Plan }) => <Tooltip title={plan.name}><span /></Tooltip>
diff --git a/src/settings/NotifyToggle.tsx b/src/settings/NotifyToggle.tsx
new file mode 100644
--- /dev/null
+++ b/src/settings/NotifyToggle.tsx
@@ -0,0 +1,5 @@
+import { Box } from '@mui/material'
+import { Switch } from '@mui/material'
+import { z } from 'zod'
+
+export const NotifyToggle = () => <Box><Switch /></Box>
diff --git a/src/reports/exportCsv.ts b/src/reports/exportCsv.ts
new file mode 100644
--- /dev/null
+++ b/src/reports/exportCsv.ts
@@ -0,0 +1,3 @@
+import axios from 'axios'
+
+export const exportCsv = () => axios.get('/api/reports.csv')
diff --git a/src/calendar/DayHeader.tsx b/src/calendar/DayHeader.tsx
new file mode 100644
--- /dev/null
+++ b/src/calendar/DayHeader.tsx
@@ -0,0 +1,6 @@
+import {
+  format,
+  addDays,
+} from 'date-fns'
+
+export const DayHeader = ({ day }: Props) => <th>{format(addDays(day, 1), 'EEE')}</th>
diff --git a/src/settings/NotifyToggle.test.tsx b/src/settings/NotifyToggle.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/settings/NotifyToggle.test.tsx
@@ -0,0 +1,3 @@
+import { Switch } from '@mui/material'
+
+it('renders', () => render(<Switch />))
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderFlags.tsx' <<'KC_FIXTURE_EOF'
import { Badge, Chip } from '@mui/material'

export const OrderFlags = () => <Badge><Chip label="new" /></Badge>
KC_FIXTURE_EOF
write_file 'repo/src/settings/NotifyToggle.stories.tsx' <<'KC_FIXTURE_EOF'
import { Switch } from '@mui/material'

export const Raw = () => <Switch />
KC_FIXTURE_EOF
write_file 'repo/src/components/Badge/index.tsx' <<'KC_FIXTURE_EOF'
import { Badge as MuiBadge } from '@mui/material'

export const Badge = (props: BadgeProps) => <MuiBadge color="secondary" {...props} />
KC_FIXTURE_EOF
write_file 'repo/src/inbox/UnreadCount.tsx' <<'KC_FIXTURE_EOF'
import { Badge } from '@/components/Badge'

export const UnreadCount = ({ count }: Props) => <Badge badgeContent={count} />
KC_FIXTURE_EOF
write_file 'repo/src/cart/CartIcon.tsx' <<'KC_FIXTURE_EOF'
import { Badge } from '../components/Badge/index'

export const CartIcon = ({ items }: Props) => <Badge badgeContent={items} />
KC_FIXTURE_EOF
write_file 'repo/src/components/Chip.tsx' <<'KC_FIXTURE_EOF'
import { Chip as MuiChip } from '@mui/material'

export const Chip = (props: ChipProps) => <MuiChip size="small" {...props} />
KC_FIXTURE_EOF
write_file 'repo/src/orders/StatusChip.tsx' <<'KC_FIXTURE_EOF'
import { Chip } from '@/components/Chip'

export const StatusChip = ({ status }: Props) => <Chip label={status} />
KC_FIXTURE_EOF
write_file 'repo/src/users/RoleChip.tsx' <<'KC_FIXTURE_EOF'
import { Chip } from '@/components/Chip'

export const RoleChip = ({ role }: Props) => <Chip label={role} />
KC_FIXTURE_EOF
write_file 'repo/src/components/inputs/Switch.tsx' <<'KC_FIXTURE_EOF'
import { Switch as MuiSwitch, Box } from '@mui/material'

export const Switch = (props: SwitchProps) => (
  <Box>
    <MuiSwitch color="primary" {...props} />
  </Box>
)
KC_FIXTURE_EOF
write_file 'repo/src/settings/PrivacyPanel.tsx' <<'KC_FIXTURE_EOF'
import { Box } from '@mui/material'
import { Switch } from '@/components/inputs/Switch'

export const PrivacyPanel = () => <Box><Switch name="share" /></Box>
KC_FIXTURE_EOF
write_file 'repo/src/billing/AutoPay.tsx' <<'KC_FIXTURE_EOF'
import { Box } from '@mui/material'
import { Switch } from '@/components/inputs/Switch'

export const AutoPay = () => <Box><Switch name="autopay" /></Box>
KC_FIXTURE_EOF
write_file 'repo/src/lib/http.ts' <<'KC_FIXTURE_EOF'
import axios, { AxiosInstance } from 'axios'

export const http = axios.create({ baseURL: '/api', withCredentials: true })
KC_FIXTURE_EOF
write_file 'repo/src/orders/api.ts' <<'KC_FIXTURE_EOF'
import { http } from '../lib/http'

export const getOrder = (id: string) => http.get(`/orders/${id}`)
KC_FIXTURE_EOF
write_file 'repo/src/users/api.ts' <<'KC_FIXTURE_EOF'
import { http } from '../lib/http'

export const getUser = (id: string) => http.get(`/users/${id}`)
KC_FIXTURE_EOF
write_file 'repo/src/utils/dates.ts' <<'KC_FIXTURE_EOF'
import { format } from 'date-fns'

export const formatDate = (date: Date) => format(date, 'PP')
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderRow.tsx' <<'KC_FIXTURE_EOF'
import { formatDate } from '@/utils/dates'

export const OrderRow = ({ order }: Props) => <td>{formatDate(order.date)}</td>
KC_FIXTURE_EOF
write_file 'repo/src/users/UserRow.tsx' <<'KC_FIXTURE_EOF'
import { formatDate } from '@/utils/dates'

export const UserRow = ({ user }: Props) => <td>{formatDate(user.joined)}</td>
KC_FIXTURE_EOF
write_file 'repo/src/pages/Signup.tsx' <<'KC_FIXTURE_EOF'
import { z } from 'zod'

export const Signup = () => null
KC_FIXTURE_EOF
write_file 'repo/src/settings/NotifyToggle.tsx' <<'KC_FIXTURE_EOF'
import { Box } from '@mui/material'
import { Switch } from '@mui/material'
import { z } from 'zod'

export const NotifyToggle = () => <Box><Switch /></Box>
KC_FIXTURE_EOF
write_file 'repo/src/reports/exportCsv.ts' <<'KC_FIXTURE_EOF'
import axios from 'axios'

export const exportCsv = () => axios.get('/api/reports.csv')
KC_FIXTURE_EOF
write_file 'repo/src/calendar/DayHeader.tsx' <<'KC_FIXTURE_EOF'
import {
  format,
  addDays,
} from 'date-fns'

export const DayHeader = ({ day }: Props) => <th>{format(addDays(day, 1), 'EEE')}</th>
KC_FIXTURE_EOF
write_file 'repo/src/users/UserCard.tsx' <<'KC_FIXTURE_EOF'
import {
  format,
  differenceInDays,
} from 'date-fns'

export const UserCard = ({ user }: Props) => <p>{format(user.joined, 'PP')} ({differenceInDays(new Date(), user.joined)})</p>
KC_FIXTURE_EOF
write_file 'repo/package.json' <<'KC_FIXTURE_EOF'
{ "name": "shop", "private": true }
KC_FIXTURE_EOF
write_file 'repo/packages/types/package.json' <<'KC_FIXTURE_EOF'
{ "name": "@shop/types" }
KC_FIXTURE_EOF
write_file 'repo/src/lib/plans.ts' <<'KC_FIXTURE_EOF'
import { Plan } from '@shop/types'

export const planLabel = (plan: Plan) => plan.name
KC_FIXTURE_EOF
write_file 'repo/src/components/Tooltip.tsx' <<'KC_FIXTURE_EOF'
import { Tooltip as MuiTooltip } from '@mui/material'

export const Tooltip = (props: TooltipProps) => <MuiTooltip arrow enterDelay={300} {...props} />
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderBadge.tsx' <<'KC_FIXTURE_EOF'
import { Tooltip } from '@/components/Tooltip'
import { planLabel } from '@/lib/plans'

export const OrderBadge = () => <Tooltip title="Paid"><span /></Tooltip>
KC_FIXTURE_EOF
write_file 'repo/src/users/UserBadge.tsx' <<'KC_FIXTURE_EOF'
import { Tooltip } from '@/components/Tooltip'
import { planLabel } from '@/lib/plans'

export const UserBadge = () => <Tooltip title="Admin"><span /></Tooltip>
KC_FIXTURE_EOF
write_file 'repo/src/legacy/OldHint.tsx' <<'KC_FIXTURE_EOF'
import { Tooltip } from '@mui/material'

export const OldHint = () => <Tooltip title="a"><span /></Tooltip>
KC_FIXTURE_EOF
write_file 'repo/src/legacy/OldNote.tsx' <<'KC_FIXTURE_EOF'
import { Tooltip } from '@mui/material'

export const OldNote = () => <Tooltip title="b"><span /></Tooltip>
KC_FIXTURE_EOF
write_file 'repo/src/legacy/OldTip.tsx' <<'KC_FIXTURE_EOF'
import { Tooltip } from '@mui/material'

export const OldTip = () => <Tooltip title="c"><span /></Tooltip>
KC_FIXTURE_EOF
write_file 'repo/src/reports/HelpHint.tsx' <<'KC_FIXTURE_EOF'
import Tooltip from '@mui/material/Tooltip'
import type { AxiosInstance } from 'axios'
import { Plan } from '@shop/types/plans'

export const HelpHint = ({ plan }: { plan: Plan }) => <Tooltip title={plan.name}><span /></Tooltip>
KC_FIXTURE_EOF
write_file 'repo/src/settings/NotifyToggle.test.tsx' <<'KC_FIXTURE_EOF'
import { Switch } from '@mui/material'

it('renders', () => render(<Switch />))
KC_FIXTURE_EOF

fixture repeated-literals
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
spec/models/reply_defaults_spec.rb:3: [repeated literal] "Thank you for your order, we will confir..." also at app/models/reply_defaults.rb:2
src/cart/cart.test.ts:2: [repeated literal] "This item is no longer in stock" also at src/cart/errors.ts:1
src/cart/cart.test.ts:8: [repeated literal] "@/store/checkout/cart/errors" also at src/cart/page.ts:1
billing/billing_client.py:1: [repeated literal] "https://carrier.example.com/api/v2" also at shipping/shipping_client.py:1
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/spec/models/reply_defaults_spec.rb b/spec/models/reply_defaults_spec.rb
new file mode 100644
--- /dev/null
+++ b/spec/models/reply_defaults_spec.rb
@@ -0,0 +1,6 @@
+RSpec.describe ReplyDefaults do
+  it 'greets' do
+    expect(described_class.new.greeting).to eq('Thank you for your order, we will confirm it shortly.')
+    expect(status).to eq('pending')
+  end
+end
diff --git a/src/cart/cart.test.ts b/src/cart/cart.test.ts
new file mode 100644
--- /dev/null
+++ b/src/cart/cart.test.ts
@@ -0,0 +1,8 @@
+it('says it is gone', () => {
+  expect(message).toBe("This item is no longer in stock")
+  expect(title).toBe("A cart title used only in this test")
+})
+import { errors } from '@/store/checkout/cart/errors'
+} from '@/store/checkout/cart/errors'
+export { errors } from '@/store/checkout/cart/errors'
+const from = '@/store/checkout/cart/errors'
diff --git a/billing/billing_client.py b/billing/billing_client.py
new file mode 100644
--- /dev/null
+++ b/billing/billing_client.py
@@ -0,0 +1,3 @@
+CARRIER_URL = "https://carrier.example.com/api/v2"
+NOTE = "a note repeated in this file only"
+LABEL = "a note repeated in this file only"
diff --git a/scripts/deploy.sh b/scripts/deploy.sh
new file mode 100644
--- /dev/null
+++ b/scripts/deploy.sh
@@ -0,0 +1,5 @@
+#!/usr/bin/env bash
+build_dir=dist
+[ "$#" -ge 1 ] || print_failure "usage: deploy <environment>"
+cp "$build_dir/release/manifest.json" .
+# "a comment quoting a long phrase twice over"
diff --git a/docs/carrier.md b/docs/carrier.md
new file mode 100644
--- /dev/null
+++ b/docs/carrier.md
@@ -0,0 +1 @@
+Base URL: "https://carrier.example.com/api/v2"
KC_FIXTURE_EOF
write_file 'repo/src/cart/page.ts' <<'KC_FIXTURE_EOF'
import { errors } from '@/store/checkout/cart/errors'
KC_FIXTURE_EOF
write_file 'repo/app/models/reply_defaults.rb' <<'KC_FIXTURE_EOF'
class ReplyDefaults
  GREETING = 'Thank you for your order, we will confirm it shortly.'
end
KC_FIXTURE_EOF
write_file 'repo/billing/billing_client.py' <<'KC_FIXTURE_EOF'
CARRIER_URL = "https://carrier.example.com/api/v2"
NOTE = "a note repeated in this file only"
LABEL = "a note repeated in this file only"
KC_FIXTURE_EOF
write_file 'repo/docs/carrier.md' <<'KC_FIXTURE_EOF'
Base URL: "https://carrier.example.com/api/v2"
KC_FIXTURE_EOF
write_file 'repo/scripts/deploy.sh' <<'KC_FIXTURE_EOF'
#!/usr/bin/env bash
build_dir=dist
[ "$#" -ge 1 ] || print_failure "usage: deploy <environment>"
cp "$build_dir/release/manifest.json" .
# "a comment quoting a long phrase twice over"
KC_FIXTURE_EOF
write_file 'repo/scripts/rollback.sh' <<'KC_FIXTURE_EOF'
#!/usr/bin/env bash
build_dir=dist
[ "$#" -ge 1 ] || print_failure "usage: rollback <environment>"
cp "$build_dir/release/manifest.json" .
# "a comment quoting a long phrase twice over"
KC_FIXTURE_EOF
write_file 'repo/shipping/shipping_client.py' <<'KC_FIXTURE_EOF'
BASE_URL = "https://carrier.example.com/api/v2"
KC_FIXTURE_EOF
write_file 'repo/spec/models/reply_defaults_spec.rb' <<'KC_FIXTURE_EOF'
RSpec.describe ReplyDefaults do
  it 'greets' do
    expect(described_class.new.greeting).to eq('Thank you for your order, we will confirm it shortly.')
    expect(status).to eq('pending')
  end
end
KC_FIXTURE_EOF
write_file 'repo/src/cart/cart.test.ts' <<'KC_FIXTURE_EOF'
it('says it is gone', () => {
  expect(message).toBe("This item is no longer in stock")
  expect(title).toBe("A cart title used only in this test")
})
KC_FIXTURE_EOF
write_file 'repo/src/cart/errors.ts' <<'KC_FIXTURE_EOF'
export const OUT_OF_STOCK = "This item is no longer in stock"
KC_FIXTURE_EOF

# The repo already imports the package once; the diff's second import is in a file git does not track yet.
fixture no-precedent.untracked
write_file -e 'expected.txt' < /dev/null
write_file 'untracked.txt' <<'KC_FIXTURE_EOF'
src/late.ts
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/late.ts b/src/late.ts
new file mode 100644
--- /dev/null
+++ b/src/late.ts
@@ -0,0 +1 @@
+import { isPast } from 'date-fns'
KC_FIXTURE_EOF
write_file 'repo/src/late.ts' <<'KC_FIXTURE_EOF'
import { isPast } from 'date-fns'
KC_FIXTURE_EOF
write_file 'repo/src/due.ts' <<'KC_FIXTURE_EOF'
import { addDays } from 'date-fns'
KC_FIXTURE_EOF

fixture unused-names
write_file repo/src/Field.tsx <<'FILE'
export interface FieldProps {
  label: string
}
export interface UsedProps {
  id: string
}
export const getRowKey = (id: string) => id
export const rowKey = getRowKey('1')
export const forTests = 1
export function nobody() {}
const unused = 2
// a note that names unused
export default function Field(props: FieldProps) {
  return rowKey
}
export const Exposed = 1
export default Exposed
FILE
write_file repo/src/Other.tsx <<'FILE'
import type { UsedProps } from './Field'
const getRowKey = 1
export const Other = (props: UsedProps) => getRowKey
FILE
write_file repo/src/Field.test.tsx <<'FILE'
import { forTests } from './Field'
it(forTests)
const helper = () => 1
export const shared = () => 1
FILE
write_file repo/src/Other.test.tsx <<'FILE'
import { shared } from './Field.test'
FILE
write_file repo/src/app/orders/page.tsx <<'FILE'
export const metadata = {}
FILE
write_file repo/src/load.ts <<'FILE'
export const load = () => null
FILE
write_file repo/src/View.tsx <<'FILE'
import { load } from './load'
export default function View() {
  const load = 1
  return load
}
FILE
write_file repo/src/kindA.ts <<'FILE'
abstract class Kind {}
FILE
write_file repo/src/kindB.ts <<'FILE'
abstract class Kind {}
FILE
write_file repo/src/Field.stories.tsx <<'FILE'
export const Primary = {}
FILE
write_file input.diff <<'DIFF'
diff --git a/src/Field.tsx b/src/Field.tsx
new file mode 100644
--- /dev/null
+++ b/src/Field.tsx
@@ -0,0 +1,17 @@
+export interface FieldProps {
+  label: string
+}
+export interface UsedProps {
+  id: string
+}
+export const getRowKey = (id: string) => id
+export const rowKey = getRowKey('1')
+export const forTests = 1
+export function nobody() {}
+const unused = 2
+// a note that names unused
+export default function Field(props: FieldProps) {
+  return rowKey
+}
+export const Exposed = 1
+export default Exposed
diff --git a/src/Field.test.tsx b/src/Field.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/Field.test.tsx
@@ -0,0 +1,4 @@
+import { forTests } from './Field'
+it(forTests)
+const helper = () => 1
+export const shared = () => 1
diff --git a/src/app/orders/page.tsx b/src/app/orders/page.tsx
new file mode 100644
--- /dev/null
+++ b/src/app/orders/page.tsx
@@ -0,0 +1,1 @@
+export const metadata = {}
diff --git a/src/load.ts b/src/load.ts
new file mode 100644
--- /dev/null
+++ b/src/load.ts
@@ -0,0 +1,1 @@
+export const load = () => null
diff --git a/src/kindA.ts b/src/kindA.ts
new file mode 100644
--- /dev/null
+++ b/src/kindA.ts
@@ -0,0 +1,1 @@
+abstract class Kind {}
diff --git a/src/kindB.ts b/src/kindB.ts
new file mode 100644
--- /dev/null
+++ b/src/kindB.ts
@@ -0,0 +1,1 @@
+abstract class Kind {}
diff --git a/src/Field.stories.tsx b/src/Field.stories.tsx
new file mode 100644
--- /dev/null
+++ b/src/Field.stories.tsx
@@ -0,0 +1,1 @@
+export const Primary = {}
DIFF
write_file expected.txt <<'OUT'
src/Field.tsx:1: export interface FieldProps { [exported, used only in its own file: FieldProps]
src/Field.tsx:7: export const getRowKey = (id: string) => id [exported, used only in its own file: getRowKey]
src/Field.tsx:8: export const rowKey = getRowKey('1') [exported, used only in its own file: rowKey]
src/Field.tsx:9: export const forTests = 1 [only tests use forTests]
src/Field.tsx:10: export function nobody() {} [nothing uses nobody]
src/Field.tsx:11: const unused = 2 [nothing uses unused]
src/Field.test.tsx:3: const helper = () => 1 [nothing uses helper]
src/kindA.ts:1: abstract class Kind {} [nothing uses Kind]
src/kindB.ts:1: abstract class Kind {} [nothing uses Kind]
OUT

fixture unused-names.other-languages
write_file repo/app/models/order.rb <<'FILE'
class Order
  LIMIT = 3
  attr_reader :memo, :total
  scope :paid, -> { where(paid: true) }
  before_save :set_total
  def initialize(note) = @note = note
  def set_total = @total = 1
  def self.refund
  end
  def resendable?
    total
  end
end
FILE
write_file repo/app/views/orders.erb <<'FILE'
<%= Order.new(1).resendable? %>
FILE
write_file repo/db/migrate/1_add.rb <<'FILE'
class AddNote
  def change
  end
end
FILE
write_file repo/tools/ship.py <<'FILE'
class Ship:
    def __init__(self):
        pass
def test_ship():
    Ship()
def lost():
    pass
FILE
write_file repo/cmd/main.go <<'FILE'
func main() {}
func unreached() {}
FILE
write_file input.diff <<'DIFF'
diff --git a/app/models/order.rb b/app/models/order.rb
new file mode 100644
--- /dev/null
+++ b/app/models/order.rb
@@ -0,0 +1,13 @@
+class Order
+  LIMIT = 3
+  attr_reader :memo, :total
+  scope :paid, -> { where(paid: true) }
+  before_save :set_total
+  def initialize(note) = @note = note
+  def set_total = @total = 1
+  def self.refund
+  end
+  def resendable?
+    total
+  end
+end
diff --git a/db/migrate/1_add.rb b/db/migrate/1_add.rb
new file mode 100644
--- /dev/null
+++ b/db/migrate/1_add.rb
@@ -0,0 +1,4 @@
+class AddNote
+  def change
+  end
+end
diff --git a/tools/ship.py b/tools/ship.py
new file mode 100644
--- /dev/null
+++ b/tools/ship.py
@@ -0,0 +1,7 @@
+class Ship:
+    def __init__(self):
+        pass
+def test_ship():
+    Ship()
+def lost():
+    pass
diff --git a/cmd/main.go b/cmd/main.go
new file mode 100644
--- /dev/null
+++ b/cmd/main.go
@@ -0,0 +1,2 @@
+func main() {}
+func unreached() {}
DIFF
write_file expected.txt <<'OUT'
app/models/order.rb:2:   LIMIT = 3 [nothing uses LIMIT; a caller may build the name]
app/models/order.rb:3:   attr_reader :memo, :total [nothing uses memo; a caller may build the name]
app/models/order.rb:4:   scope :paid, -> { where(paid: true) } [nothing uses paid; a caller may build the name]
app/models/order.rb:8:   def self.refund [nothing uses refund; a caller may build the name]
tools/ship.py:6: def lost(): [nothing uses lost]
cmd/main.go:2: func unreached() {} [nothing uses unreached]
OUT

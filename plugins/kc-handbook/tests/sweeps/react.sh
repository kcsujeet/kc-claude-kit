# shellcheck shell=bash
# The react sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture cache-updates
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/team/useRenameMember.ts:1:       queryClient.invalidateQueries({ queryKey: ['members'] })
src/team/useRenameMember.ts:3:       queryClient.setQueryData(['member', id], member)
src/team/useRenameMember.ts:4:       void refetch()
src/team/useRenameMember.ts:5:       queryClient.refetchQueries({ queryKey: ['projects'] })
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/team/useRenameMember.ts b/src/team/useRenameMember.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/team/useRenameMember.ts
@@ -0,0 +1,7 @@
+      queryClient.invalidateQueries({ queryKey: ['members'] })
+      // Keep the projects list fresh after any member change.
+      queryClient.setQueryData(['member', id], member)
+      void refetch()
+      queryClient.refetchQueries({ queryKey: ['projects'] })
+      const isRefetching = useIsFetching()
+      mutate(payload)
KC_FIXTURE_EOF

fixture effect-only-component
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/analytics/TrackPageView.tsx:7:   return null
src/billing/PollInvoices.tsx:10:   return null
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/analytics/TrackPageView.tsx b/src/analytics/TrackPageView.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/analytics/TrackPageView.tsx
@@ -0,0 +1,8 @@
+import { useEffect } from 'react'
+
+export function TrackPageView({ page }: { page: string }) {
+  useEffect(() => {
+    track('page_viewed', { page })
+  }, [page])
+  return null
+}
diff --git a/src/billing/InvoiceBadge.tsx b/src/billing/InvoiceBadge.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/billing/InvoiceBadge.tsx
@@ -0,0 +1,10 @@
+import { useEffect, useState } from 'react'
+
+export function InvoiceBadge({ id }: { id: string }) {
+  const [seen, setSeen] = useState(false)
+  useEffect(() => setSeen(true), [id])
+  if (!seen) return null
+  return (
+    <span>{id}</span>
+  )
+}
diff --git a/src/billing/PollInvoices.tsx b/src/billing/PollInvoices.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/billing/PollInvoices.tsx
@@ -0,0 +1,11 @@
+import { useEffect } from 'react'
+
+const POLL_INTERVAL_MS = 5000
+
+export const PollInvoices = () => {
+  useEffect(() => {
+    const timer = setInterval(refresh, POLL_INTERVAL_MS)
+    return () => clearInterval(timer)
+  }, [])
+  return null
+}
diff --git a/src/billing/useInvoiceFilter.tsx b/src/billing/useInvoiceFilter.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/billing/useInvoiceFilter.tsx
@@ -0,0 +1,4 @@
+export function useInvoiceFilter(filter?: string) {
+  if (!filter) return null
+  return filter.trim()
+}
KC_FIXTURE_EOF
write_file 'repo/src/analytics/TrackPageView.tsx' <<'KC_FIXTURE_EOF'
import { useEffect } from 'react'

export function TrackPageView({ page }: { page: string }) {
  useEffect(() => {
    track('page_viewed', { page })
  }, [page])
  return null
}
KC_FIXTURE_EOF
write_file 'repo/src/billing/InvoiceBadge.tsx' <<'KC_FIXTURE_EOF'
import { useEffect, useState } from 'react'

export function InvoiceBadge({ id }: { id: string }) {
  const [seen, setSeen] = useState(false)
  useEffect(() => setSeen(true), [id])
  if (!seen) return null
  return (
    <span>{id}</span>
  )
}
KC_FIXTURE_EOF
write_file 'repo/src/billing/PollInvoices.tsx' <<'KC_FIXTURE_EOF'
import { useEffect } from 'react'

const POLL_INTERVAL_MS = 5000

export const PollInvoices = () => {
  useEffect(() => {
    const timer = setInterval(refresh, POLL_INTERVAL_MS)
    return () => clearInterval(timer)
  }, [])
  return null
}
KC_FIXTURE_EOF
write_file 'repo/src/billing/useInvoiceFilter.tsx' <<'KC_FIXTURE_EOF'
export function useInvoiceFilter(filter?: string) {
  if (!filter) return null
  return filter.trim()
}
KC_FIXTURE_EOF

fixture forward-ref
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/forms/NameField.tsx:1: import { forwardRef } from 'react'
src/forms/NameField.tsx:2: export const NameField = forwardRef<HTMLInputElement, Props>((props, ref) => <input ref={ref} {...props} />)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/forms/NameField.tsx b/src/forms/NameField.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/forms/NameField.tsx
@@ -0,0 +1,4 @@
+import { forwardRef } from 'react'
+export const NameField = forwardRef<HTMLInputElement, Props>((props, ref) => <input ref={ref} {...props} />)
+export function EmailField({ ref, ...props }: Props) { return <input ref={ref} {...props} /> }
+const myForwardRefHelper = 1
KC_FIXTURE_EOF

fixture index-key
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/cart/CartLines.tsx:1: {lines.map((line, index) => <li key={index}>{line.name}</li>)}
src/cart/CartLines.tsx:2: {rows.map((row, i) => <Row key={`row-${i}`} row={row} />)}
src/cart/CartLines.tsx:5: {tabs.map((tab, idx) => <Tab key={idx} tab={tab} />)}
src/cart/CartLines.tsx:6: {cells.map((cell, i) => <Cell key={`${cell.row}-${i}`} cell={cell} />)}
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/cart/CartLines.tsx b/src/cart/CartLines.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/cart/CartLines.tsx
@@ -0,0 +1,7 @@
+{lines.map((line, index) => <li key={index}>{line.name}</li>)}
+{rows.map((row, i) => <Row key={`row-${i}`} row={row} />)}
+{lines.map((line) => <li key={line.sku}>{line.name}</li>)}
+{items.map((item) => <Item key={item.index} item={item} />)}
+{tabs.map((tab, idx) => <Tab key={idx} tab={tab} />)}
+{cells.map((cell, i) => <Cell key={`${cell.row}-${i}`} cell={cell} />)}
+{cells.map((cell) => <Cell key={`${cell.row}-${cell.col}`} cell={cell} />)}
KC_FIXTURE_EOF

fixture memo-hooks
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget-table.tsx:1: const columns = useMemo(() => [{ key: 'name' }], [])
src/widget-table.tsx:2: const onSelect = useCallback((id) => select(id), [select])
src/widget-table.tsx:3: import { useMemo, useState } from 'react'
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-table.tsx b/src/widget-table.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-table.tsx
@@ -0,0 +1,6 @@
+const columns = useMemo(() => [{ key: 'name' }], [])
+const onSelect = useCallback((id) => select(id), [select])
+import { useMemo, useState } from 'react'
+const memoized = useMemoizedValue(value)
+const cb = useCallbackRef(fn)
+const [open, setOpen] = useState(false)
KC_FIXTURE_EOF

fixture mutate-async
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/use-submit-order.ts:1: const result = await someMutation.mutateAsync(variables)
src/use-submit-order.ts:3: const { mutateAsync: submitOrder } = useSubmitOrder()
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/use-submit-order.ts b/src/use-submit-order.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/use-submit-order.ts
@@ -0,0 +1,3 @@
+const result = await someMutation.mutateAsync(variables)
+someMutation.mutate(variables, { onSuccess })
+const { mutateAsync: submitOrder } = useSubmitOrder()
KC_FIXTURE_EOF

fixture pass-through-hooks
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/orders/OrderPanel.tsx:2:   const { receipt: fetchedReceipt, isLoading } = useOrderReceipt(order.id)
src/orders/OrderPanel.tsx:19:   const notes = useOrderNotes(order.id)
src/orders/OrderPanel.tsx:24:   const { label } = useOrderLabel(order.id)
src/orders/RefundPanel.tsx:2:   const { refund, isLoading } = useRefund(order.id)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/orders/OrderPanel.tsx b/src/orders/OrderPanel.tsx
new file mode 100644
--- /dev/null
+++ b/src/orders/OrderPanel.tsx
@@ -0,0 +1,27 @@
+export const OrderPanel = ({ order }: Props) => {
+  const { receipt: fetchedReceipt, isLoading } = useOrderReceipt(order.id)
+  const receipt = order.isManual ? manualReceipt(order) : fetchedReceipt
+  return <ReceiptView receipt={receipt} isLoading={isLoading} />
+}
+
+export const OrderTotals = ({ order }: Props) => {
+  const { totals } = useOrderTotals(order.id)
+  if (totals.isEmpty) return null
+  return <TotalsTable rows={totals.rows} />
+}
+
+export const OrderTitle = ({ order }: Props) => {
+  const t = useTranslations()
+  return <h2>{t('orders.title')}</h2>
+}
+
+export const OrderNotes = ({ order }: Props) => {
+  const notes = useOrderNotes(order.id)
+  return <NotesList notes={notes} />
+}
+
+export const OrderBox = ({ order }: Props) => {
+  const { label } = useOrderLabel(order.id)
+  const body = <LabelView label={label} />
+  return <Card>{body}</Card>
+}
diff --git a/src/orders/RefundPanel.tsx b/src/orders/RefundPanel.tsx
--- a/src/orders/RefundPanel.tsx
+++ b/src/orders/RefundPanel.tsx
@@ -3 +3 @@
-  return isLoading ? <Spinner /> : <RefundView refund={refund} />
+  return <RefundView refund={refund} isLoading={isLoading} />
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPanel.tsx' <<'KC_FIXTURE_EOF'
export const OrderPanel = ({ order }: Props) => {
  const { receipt: fetchedReceipt, isLoading } = useOrderReceipt(order.id)
  const receipt = order.isManual ? manualReceipt(order) : fetchedReceipt
  return <ReceiptView receipt={receipt} isLoading={isLoading} />
}

export const OrderTotals = ({ order }: Props) => {
  const { totals } = useOrderTotals(order.id)
  if (totals.isEmpty) return null
  return <TotalsTable rows={totals.rows} />
}

export const OrderTitle = ({ order }: Props) => {
  const t = useTranslations()
  return <h2>{t('orders.title')}</h2>
}

export const OrderNotes = ({ order }: Props) => {
  const notes = useOrderNotes(order.id)
  return <NotesList notes={notes} />
}

export const OrderBox = ({ order }: Props) => {
  const { label } = useOrderLabel(order.id)
  const body = <LabelView label={label} />
  return <Card>{body}</Card>
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/RefundPanel.tsx' <<'KC_FIXTURE_EOF'
export const RefundPanel = ({ order }: Props) => {
  const { refund, isLoading } = useRefund(order.id)
  return <RefundView refund={refund} isLoading={isLoading} />
}
KC_FIXTURE_EOF

fixture raw-fetch
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/billing/InvoiceList.tsx:1:   useEffect(() => { fetch('/api/invoices').then((r) => r.json()).then(setInvoices) }, [])
src/billing/InvoiceList.tsx:2:   const { data } = useQuery({ queryKey: ['invoices'], queryFn: getInvoices })
src/billing/InvoiceList.tsx:3:   axios.post('/api/invoices', body)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/billing/InvoiceList.tsx b/src/billing/InvoiceList.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/billing/InvoiceList.tsx
@@ -0,0 +1,6 @@
+  useEffect(() => { fetch('/api/invoices').then((r) => r.json()).then(setInvoices) }, [])
+  const { data } = useQuery({ queryKey: ['invoices'], queryFn: getInvoices })
+  axios.post('/api/invoices', body)
+  const { data } = useInvoices()
+  const prefetchInvoices = usePrefetch()
+  api.fetch('/x')
diff --git a/src/billing/useInvoices.ts b/src/billing/useInvoices.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/billing/useInvoices.ts
@@ -0,0 +1,1 @@
+  return useQuery({ queryKey: ['invoices'], queryFn: () => fetch('/api/invoices') })
KC_FIXTURE_EOF
fixture hand-rolled-async-flags
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/OrderList.tsx:3:   const [isRefreshing, setIsRefreshing] = useState(false) [set true and false around an awaited call]
src/RefundButton.tsx:3:   const [saving, setSaving] = useState(false) [set true and false around an awaited call]
src/StorefrontStats.tsx:3:   const [loading, setLoading] = React.useState(true) [set true and false around an awaited call]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/OrderList.tsx b/src/OrderList.tsx
new file mode 100644
--- /dev/null
+++ b/src/OrderList.tsx
@@ -0,0 +1,14 @@
+export const OrderList = () => {
+  const { data, refetch } = useOrders()
+  const [isRefreshing, setIsRefreshing] = useState(false)
+  const [open, setOpen] = useState(false)
+  const refresh = async () => {
+    setIsRefreshing(true)
+    try {
+      await refetch()
+    } finally {
+      setIsRefreshing(false)
+    }
+  }
+  return <List rows={data} onRefresh={refresh} onOpen={() => setOpen(true)} onClose={() => setOpen(false)} />
+}
diff --git a/src/RefundButton.tsx b/src/RefundButton.tsx
new file mode 100644
--- /dev/null
+++ b/src/RefundButton.tsx
@@ -0,0 +1,10 @@
+export function RefundButton({ order }: Props) {
+  const refund = useRefundOrder()
+  const [saving, setSaving] = useState(false)
+  const onClick = async () => {
+    setSaving(true)
+    await refund.mutateAsync(order.id).catch(() => undefined)
+    setSaving(false)
+  }
+  return <Button disabled={saving} onClick={onClick} />
+}
diff --git a/src/StorefrontStats.tsx b/src/StorefrontStats.tsx
new file mode 100644
--- /dev/null
+++ b/src/StorefrontStats.tsx
@@ -0,0 +1,9 @@
+export const StorefrontStats = ({ id }: Props) => {
+  const [stats, setStats] = React.useState<Stats>()
+  const [loading, setLoading] = React.useState(true)
+  React.useEffect(() => {
+    setLoading(true)
+    fetchStats(id).then(setStats).finally(() => setLoading(false))
+  }, [id])
+  return loading ? <Spinner /> : <Stats value={stats} />
+}
KC_FIXTURE_EOF
write_file 'repo/src/OrderList.tsx' <<'KC_FIXTURE_EOF'
export const OrderList = () => {
  const { data, refetch } = useOrders()
  const [isRefreshing, setIsRefreshing] = useState(false)
  const [open, setOpen] = useState(false)
  const refresh = async () => {
    setIsRefreshing(true)
    try {
      await refetch()
    } finally {
      setIsRefreshing(false)
    }
  }
  return <List rows={data} onRefresh={refresh} onOpen={() => setOpen(true)} onClose={() => setOpen(false)} />
}
KC_FIXTURE_EOF
write_file 'repo/src/RefundButton.tsx' <<'KC_FIXTURE_EOF'
export function RefundButton({ order }: Props) {
  const refund = useRefundOrder()
  const [saving, setSaving] = useState(false)
  const onClick = async () => {
    setSaving(true)
    await refund.mutateAsync(order.id).catch(() => undefined)
    setSaving(false)
  }
  return <Button disabled={saving} onClick={onClick} />
}
KC_FIXTURE_EOF
write_file 'repo/src/StorefrontStats.tsx' <<'KC_FIXTURE_EOF'
export const StorefrontStats = ({ id }: Props) => {
  const [stats, setStats] = React.useState<Stats>()
  const [loading, setLoading] = React.useState(true)
  React.useEffect(() => {
    setLoading(true)
    fetchStats(id).then(setStats).finally(() => setLoading(false))
  }, [id])
  return loading ? <Spinner /> : <Stats value={stats} />
}
KC_FIXTURE_EOF

# Only the setter by its own name counts (`resetLoading` is not `setLoading`); a flag set one way only,
# a state with no setter, and a useState line the diff does not add are not listed.
fixture hand-rolled-async-flags.edges
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/Checkout.tsx:2:   const [paying, setPaying] = useState(false) [set true and false around an awaited call]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/Checkout.tsx b/src/Checkout.tsx
new file mode 100644
--- /dev/null
+++ b/src/Checkout.tsx
@@ -0,0 +1,15 @@
+export const Checkout = () => {
+  const [paying, setPaying] = useState(false)
+  const [loading, setLoading] = useState(false)
+  const [busy, setBusy] = useState(false)
+  const [steps] = useState(3)
+  const pay = async () => {
+    setPaying(true)
+    resetLoading(true)
+    setBusy(true)
+    await submitPayment()
+    resetLoading(false)
+    setPaying(false)
+  }
+  return <Pay onPay={pay} />
+}
diff --git a/src/Wizard.tsx b/src/Wizard.tsx
--- a/src/Wizard.tsx
+++ b/src/Wizard.tsx
@@ -2,2 +2,3 @@ export const Wizard = () => {
   const [saving, setSaving] = useState(false)
+  // Saves each step.
   const save = async () => {
KC_FIXTURE_EOF
write_file 'repo/src/Checkout.tsx' <<'KC_FIXTURE_EOF'
export const Checkout = () => {
  const [paying, setPaying] = useState(false)
  const [loading, setLoading] = useState(false)
  const [busy, setBusy] = useState(false)
  const [steps] = useState(3)
  const pay = async () => {
    setPaying(true)
    resetLoading(true)
    setBusy(true)
    await submitPayment()
    resetLoading(false)
    setPaying(false)
  }
  return <Pay onPay={pay} />
}
KC_FIXTURE_EOF
write_file 'repo/src/Wizard.tsx' <<'KC_FIXTURE_EOF'
export const Wizard = () => {
  const [saving, setSaving] = useState(false)
  // Saves each step.
  const save = async () => {
    setSaving(true)
    await saveStep()
    setSaving(false)
  }
  return <Step onSave={save} />
}
KC_FIXTURE_EOF
fixture unstable-deps
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/OrderFilters.tsx:9:   }, [statusOptions, reset]) [statusOptions is a new value every render]
src/RefundDialog.tsx:4:   const submit = useCallback(() => onConfirm(order.id), [onConfirm, order.id]) [onConfirm is a new value every render]
src/StorefrontMap.tsx:4:   const pins = useMemo(() => toPins(storefronts, filters), [storefronts, filters]) [filters is a new value every render]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/OrderFilters.tsx b/src/OrderFilters.tsx
new file mode 100644
--- /dev/null
+++ b/src/OrderFilters.tsx
@@ -0,0 +1,12 @@
+const SIZES = ['s', 'm']
+export const OrderFilters = ({ statuses }: Props) => {
+  const { reset } = useForm()
+  const statusOptions = statuses.map((status) => ({ value: status, label: status }))
+  const sizes = useMemo(() => SIZES.map((size) => ({ value: size })), [])
+  useEffect(() => {
+    reset({ status: statusOptions[0]?.value })
+    reset({ size: sizes[0]?.value })
+  }, [statusOptions, reset])
+  useEffect(() => reset({}), [sizes, SIZES])
+  return <Select options={statusOptions} />
+}
diff --git a/src/StorefrontMap.tsx b/src/StorefrontMap.tsx
new file mode 100644
--- /dev/null
+++ b/src/StorefrontMap.tsx
@@ -0,0 +1,6 @@
+export function StorefrontMap({ storefronts, region }: Props) {
+  const filters = { region, open: true }
+  const [zoom, setZoom] = useState(3)
+  const pins = useMemo(() => toPins(storefronts, filters), [storefronts, filters])
+  return <Map pins={pins} zoom={zoom} onZoom={setZoom} />
+}
diff --git a/src/RefundDialog.tsx b/src/RefundDialog.tsx
new file mode 100644
--- /dev/null
+++ b/src/RefundDialog.tsx
@@ -0,0 +1,6 @@
+export const RefundDialog = ({ order, refund }: Props) => {
+  const onConfirm = (id: string) => refund(id)
+  const onCancel = useCallback(() => undefined, [])
+  const submit = useCallback(() => onConfirm(order.id), [onConfirm, order.id])
+  return <Dialog onSubmit={submit} onCancel={onCancel} />
+}
KC_FIXTURE_EOF
write_file 'repo/src/OrderFilters.tsx' <<'KC_FIXTURE_EOF'
const SIZES = ['s', 'm']
export const OrderFilters = ({ statuses }: Props) => {
  const { reset } = useForm()
  const statusOptions = statuses.map((status) => ({ value: status, label: status }))
  const sizes = useMemo(() => SIZES.map((size) => ({ value: size })), [])
  useEffect(() => {
    reset({ status: statusOptions[0]?.value })
    reset({ size: sizes[0]?.value })
  }, [statusOptions, reset])
  useEffect(() => reset({}), [sizes, SIZES])
  return <Select options={statusOptions} />
}
KC_FIXTURE_EOF
write_file 'repo/src/StorefrontMap.tsx' <<'KC_FIXTURE_EOF'
export function StorefrontMap({ storefronts, region }: Props) {
  const filters = { region, open: true }
  const [zoom, setZoom] = useState(3)
  const pins = useMemo(() => toPins(storefronts, filters), [storefronts, filters])
  return <Map pins={pins} zoom={zoom} onZoom={setZoom} />
}
KC_FIXTURE_EOF
write_file 'repo/src/RefundDialog.tsx' <<'KC_FIXTURE_EOF'
export const RefundDialog = ({ order, refund }: Props) => {
  const onConfirm = (id: string) => refund(id)
  const onCancel = useCallback(() => undefined, [])
  const submit = useCallback(() => onConfirm(order.id), [onConfirm, order.id])
  return <Dialog onSubmit={submit} onCancel={onCancel} />
}
KC_FIXTURE_EOF


# A call ending in `[x])` after a one-line hook, or after a hook with no dependency array, is not a
# dependency array; a hook and value the diff leaves untouched are not listed.
fixture unstable-deps.edges
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/Cart.tsx:10:   }, [items]) [items is a new value every render]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/Cart.tsx b/src/Cart.tsx
new file mode 100644
--- /dev/null
+++ b/src/Cart.tsx
@@ -0,0 +1,12 @@
+export const Cart = ({ rows, run }: Props) => {
+  const items = rows.map((row) => row.item)
+  const options = { currency: 'EUR' }
+  const total = useMemo(() => rows.length, [rows])
+  const other = compute([items])
+  useEffect(run)
+  const label = format([options])
+  useEffect(() => {
+    track(items)
+  }, [items])
+  return <Total value={total} other={other} label={label} />
+}
diff --git a/src/Ledger.tsx b/src/Ledger.tsx
--- a/src/Ledger.tsx
+++ b/src/Ledger.tsx
@@ -5,2 +5,3 @@ export const Ledger = ({ rows }: Props) => {
   }, [entries])
+  // Posted rows only.
   return <Table rows={entries} />
KC_FIXTURE_EOF
write_file 'repo/src/Cart.tsx' <<'KC_FIXTURE_EOF'
export const Cart = ({ rows, run }: Props) => {
  const items = rows.map((row) => row.item)
  const options = { currency: 'EUR' }
  const total = useMemo(() => rows.length, [rows])
  const other = compute([items])
  useEffect(run)
  const label = format([options])
  useEffect(() => {
    track(items)
  }, [items])
  return <Total value={total} other={other} label={label} />
}
KC_FIXTURE_EOF
write_file 'repo/src/Ledger.tsx' <<'KC_FIXTURE_EOF'
export const Ledger = ({ rows }: Props) => {
  const entries = rows.filter((row) => row.posted)
  useEffect(() => {
    sync(entries)
  }, [entries])
  // Posted rows only.
  return <Table rows={entries} />
}
KC_FIXTURE_EOF
# A `$` in the setter's name is part of the name, not the end of the line.
fixture hand-rolled-async-flags.dollar
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/Upload.tsx:2:   const [sending, set$Sending] = useState(false) [set true and false around an awaited call]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/Upload.tsx b/src/Upload.tsx
new file mode 100644
--- /dev/null
+++ b/src/Upload.tsx
@@ -0,0 +1,8 @@
+export function Upload({ file }) {
+  const [sending, set$Sending] = useState(false)
+  const send = async () => {
+    set$Sending(true)
+    await upload(file)
+    set$Sending(false)
+  }
+}
KC_FIXTURE_EOF
write_file 'repo/src/Upload.tsx' <<'KC_FIXTURE_EOF'
export function Upload({ file }) {
  const [sending, set$Sending] = useState(false)
  const send = async () => {
    set$Sending(true)
    await upload(file)
    set$Sending(false)
  }
}
KC_FIXTURE_EOF

# A call in a hook's body that ends in `[x])` is not the hook's dependency array; the closing
# `}, [x])` line is, and `), [x])` closes a callback that returns an expression.
fixture unstable-deps.body-call
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/Playlist.tsx:7:   }, [settings]) [settings is a new value every render]
src/Playlist.tsx:10:   ), [tracks]) [tracks is a new value every render]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/Playlist.tsx b/src/Playlist.tsx
new file mode 100644
--- /dev/null
+++ b/src/Playlist.tsx
@@ -0,0 +1,11 @@
+export function Playlist({ songs }) {
+  const tracks = songs.map((song) => song.id)
+  const settings = { shuffle: true }
+  useEffect(() => {
+    setQueue([tracks])
+    play()
+  }, [settings])
+  const total = useMemo(() => (
+    tracks.length
+  ), [tracks])
+}
KC_FIXTURE_EOF
write_file 'repo/src/Playlist.tsx' <<'KC_FIXTURE_EOF'
export function Playlist({ songs }) {
  const tracks = songs.map((song) => song.id)
  const settings = { shuffle: true }
  useEffect(() => {
    setQueue([tracks])
    play()
  }, [settings])
  const total = useMemo(() => (
    tracks.length
  ), [tracks])
}
KC_FIXTURE_EOF

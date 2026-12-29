# shellcheck shell=bash
# The react scan fixtures, written by scans.test.sh into a scratch folder: each `fixture` is a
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

fixture changed-flag-guards
write_file 'repo/src/orders/useOrderForm.ts' <<'KC_FIXTURE_EOF'
export function useOrderForm({ getFieldState, setValue, formState: { dirtyFields, isDirty } }) {
  const followStore = (store) => {
    if (!getFieldState('title').isDirty) setValue('title', store.name)
    if (dirtyFields.total) return
    setValue('total', store.minimum)
    const { isTouched } = getFieldState(getName('note'))
    const { note } = dirtyFields
    if (get(touchedFields, 'note') || touchedFields['note']) return
  }
  // getFieldState('note').isDirty is not read here.
  const noteError = getFieldState('note').error
  return { followStore, noteError, canSave: isDirty }
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/useTotal.ts' <<'KC_FIXTURE_EOF'
export function useTotal() {
  const { field, fieldState } = useController({ name: 'total' })
  const fill = (total) => fieldState.isDirty || resetField('total', { defaultValue: total })
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/SaveButton.tsx' <<'KC_FIXTURE_EOF'
export const SaveButton = ({ dirtyFields }) => <button disabled={!dirtyFields.total}>Save</button>
KC_FIXTURE_EOF
write_file 'repo/src/orders/useOrderForm.test.ts' <<'KC_FIXTURE_EOF'
if (dirtyFields.total) setValue('total', 1)
KC_FIXTURE_EOF
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/orders/useOrderForm.ts:3:     if (!getFieldState('title').isDirty) setValue('title', store.name)
src/orders/useOrderForm.ts:4:     if (dirtyFields.total) return
src/orders/useOrderForm.ts:6:     const { isTouched } = getFieldState(getName('note'))
src/orders/useOrderForm.ts:7:     const { note } = dirtyFields
src/orders/useOrderForm.ts:8:     if (get(touchedFields, 'note') || touchedFields['note']) return
src/orders/useTotal.ts:3:   const fill = (total) => fieldState.isDirty || resetField('total', { defaultValue: total })
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/orders/SaveButton.tsx b/src/orders/SaveButton.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/orders/SaveButton.tsx
@@ -0,0 +1,1 @@
+export const SaveButton = ({ dirtyFields }) => <button disabled={!dirtyFields.total}>Save</button>
diff --git a/src/orders/useOrderForm.test.ts b/src/orders/useOrderForm.test.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/orders/useOrderForm.test.ts
@@ -0,0 +1,1 @@
+if (dirtyFields.total) setValue('total', 1)
diff --git a/src/orders/useOrderForm.ts b/src/orders/useOrderForm.ts
index 0000000..1111111 100644
--- a/src/orders/useOrderForm.ts
+++ b/src/orders/useOrderForm.ts
@@ -1,12 +1,13 @@
 export function useOrderForm({ getFieldState, setValue, formState: { dirtyFields, isDirty } }) {
   const followStore = (store) => {
     if (!getFieldState('title').isDirty) setValue('title', store.name)
+    if (dirtyFields.total) return
     setValue('total', store.minimum)
     const { isTouched } = getFieldState(getName('note'))
     const { note } = dirtyFields
     if (get(touchedFields, 'note') || touchedFields['note']) return
   }
   // getFieldState('note').isDirty is not read here.
   const noteError = getFieldState('note').error
   return { followStore, noteError, canSave: isDirty }
 }
diff --git a/src/orders/useTotal.ts b/src/orders/useTotal.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/orders/useTotal.ts
@@ -0,0 +1,4 @@
+export function useTotal() {
+  const { field, fieldState } = useController({ name: 'total' })
+  const fill = (total) => fieldState.isDirty || resetField('total', { defaultValue: total })
+}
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

# The same self-closing element, props and all, twice in one file the diff adds to: on one line (a
# chip in two branches), spread over lines (a form field copied into a section), an icon copied
# into two rows, props holding `=>` or `>`, and two copies on one line. Not listed: a prop-less element (`<Divider />`), a wrapper with children (the two
# tooltips), a pair the diff does not add (the legend's badges), and a test file.
fixture repeated-jsx
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/cart/CartRow.tsx:3:     <Button onClick={() => remove(id)} size="small" /> [same element at line 4]
src/cart/CartRow.tsx:4:     <Button onClick={() => remove(id)} size="small" /> [same element at line 3]
src/cart/CartRow.tsx:5:     <Meter value={count > 0 ? count : 1} max={9} /> [same element at line 6]
src/cart/CartRow.tsx:6:     <Meter value={count > 0 ? count : 1} max={9} /> [same element at line 5]
src/cart/CartRow.tsx:7:     <Hint><Icon icon="mdi:info" /></Hint><Hint><Icon icon="mdi:info" /></Hint> [same element at line 7]
src/inbox/StatusBadges.tsx:3:     {isOn && <Chip label={t('status.on')} color="success" size="small" />} [same element at line 5]
src/inbox/StatusBadges.tsx:5:     {!isPaused && isOn && <Chip label={t('status.on')} color="success" size="small" />} [same element at line 3]
src/reports/Toolbar.tsx:4:       <Icon icon="mdi:download" width={16} /> [same element at line 8]
src/reports/Toolbar.tsx:8:       <Icon icon="mdi:download" width={16} /> [same element at line 4]
src/settings/BillingForm.tsx:3:     <TextField [same element at line 8]
src/settings/BillingForm.tsx:8:       <TextField [same element at line 3]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/inbox/StatusBadges.tsx b/src/inbox/StatusBadges.tsx
new file mode 100644
--- /dev/null
+++ b/src/inbox/StatusBadges.tsx
@@ -0,0 +1,9 @@
+export const StatusBadges = ({ isOn, isPaused }: Props) => (
+  <Stack direction="row">
+    {isOn && <Chip label={t('status.on')} color="success" size="small" />}
+    {isPaused && <Chip label={t('status.paused')} size="small" />}
+    {!isPaused && isOn && <Chip label={t('status.on')} color="success" size="small" />}
+    <Divider />
+    <Divider />
+  </Stack>
+)
diff --git a/src/settings/BillingForm.tsx b/src/settings/BillingForm.tsx
new file mode 100644
--- /dev/null
+++ b/src/settings/BillingForm.tsx
@@ -0,0 +1,14 @@
+export const BillingForm = () => (
+  <form>
+    <TextField
+      name="vat"
+      label="VAT number"
+    />
+    <Section title="Company">
+      <TextField
+        name="vat"
+        label="VAT number"
+      />
+    </Section>
+  </form>
+)
diff --git a/src/reports/Toolbar.tsx b/src/reports/Toolbar.tsx
new file mode 100644
--- /dev/null
+++ b/src/reports/Toolbar.tsx
@@ -0,0 +1,12 @@
+export const Toolbar = ({ hint }: Props) => (
+  <Box>
+    <Tooltip title={hint}>
+      <Icon icon="mdi:download" width={16} />
+      <Button onClick={exportCsv}>CSV</Button>
+    </Tooltip>
+    <Tooltip title={hint}>
+      <Icon icon="mdi:download" width={16} />
+      <Button onClick={exportPdf}>PDF</Button>
+    </Tooltip>
+  </Box>
+)
diff --git a/src/cart/CartRow.tsx b/src/cart/CartRow.tsx
new file mode 100644
--- /dev/null
+++ b/src/cart/CartRow.tsx
@@ -0,0 +1,9 @@
+export const CartRow = ({ id, count }: Props) => (
+  <Row>
+    <Button onClick={() => remove(id)} size="small" />
+    <Button onClick={() => remove(id)} size="small" />
+    <Meter value={count > 0 ? count : 1} max={9} />
+    <Meter value={count > 0 ? count : 1} max={9} />
+    <Hint><Icon icon="mdi:info" /></Hint><Hint><Icon icon="mdi:info" /></Hint>
+  </Row>
+)
diff --git a/src/charts/Legend.tsx b/src/charts/Legend.tsx
--- a/src/charts/Legend.tsx
+++ b/src/charts/Legend.tsx
@@ -4,0 +5,1 @@
+  <Typography variant="caption">Legend</Typography>
diff --git a/src/inbox/StatusBadges.test.tsx b/src/inbox/StatusBadges.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/inbox/StatusBadges.test.tsx
@@ -0,0 +1,4 @@
+it('renders', () => {
+  render(<Chip label="a" size="small" />)
+  render(<Chip label="a" size="small" />)
+})
KC_FIXTURE_EOF
write_file 'repo/src/inbox/StatusBadges.tsx' <<'KC_FIXTURE_EOF'
export const StatusBadges = ({ isOn, isPaused }: Props) => (
  <Stack direction="row">
    {isOn && <Chip label={t('status.on')} color="success" size="small" />}
    {isPaused && <Chip label={t('status.paused')} size="small" />}
    {!isPaused && isOn && <Chip label={t('status.on')} color="success" size="small" />}
    <Divider />
    <Divider />
  </Stack>
)
KC_FIXTURE_EOF
write_file 'repo/src/settings/BillingForm.tsx' <<'KC_FIXTURE_EOF'
export const BillingForm = () => (
  <form>
    <TextField
      name="vat"
      label="VAT number"
    />
    <Section title="Company">
      <TextField
        name="vat"
        label="VAT number"
      />
    </Section>
  </form>
)
KC_FIXTURE_EOF
write_file 'repo/src/reports/Toolbar.tsx' <<'KC_FIXTURE_EOF'
export const Toolbar = ({ hint }: Props) => (
  <Box>
    <Tooltip title={hint}>
      <Icon icon="mdi:download" width={16} />
      <Button onClick={exportCsv}>CSV</Button>
    </Tooltip>
    <Tooltip title={hint}>
      <Icon icon="mdi:download" width={16} />
      <Button onClick={exportPdf}>PDF</Button>
    </Tooltip>
  </Box>
)
KC_FIXTURE_EOF
write_file 'repo/src/cart/CartRow.tsx' <<'KC_FIXTURE_EOF'
export const CartRow = ({ id, count }: Props) => (
  <Row>
    <Button onClick={() => remove(id)} size="small" />
    <Button onClick={() => remove(id)} size="small" />
    <Meter value={count > 0 ? count : 1} max={9} />
    <Meter value={count > 0 ? count : 1} max={9} />
    <Hint><Icon icon="mdi:info" /></Hint><Hint><Icon icon="mdi:info" /></Hint>
  </Row>
)
KC_FIXTURE_EOF
write_file 'repo/src/charts/Legend.tsx' <<'KC_FIXTURE_EOF'
export const Legend = () => (
  <Box>
    <Badge color="primary" variant="dot" />
    <Badge color="primary" variant="dot" />
  <Typography variant="caption">Legend</Typography>
  </Box>
)
KC_FIXTURE_EOF
write_file 'repo/src/inbox/StatusBadges.test.tsx' <<'KC_FIXTURE_EOF'
it('renders', () => {
  render(<Chip label="a" size="small" />)
  render(<Chip label="a" size="small" />)
})
KC_FIXTURE_EOF

# A data-reading hook a component beside it already calls, with nothing marking the data fresh: a
# sibling field re-reading its panel's settings, a summary one folder down re-reading its page's order,
# an SWR profile read twice, and a hook whose file also defines a fresh sibling hook (useOrder). Not
# listed: a hook that is no read (useToggle), one with a preset spread into it (usePlans), one with a
# fresh time of its own (useAvatar), and one whose only other caller is its own file (useInvoice).
fixture repeated-reads
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/inbox/MailboxField.tsx:2:   const { data } = useInboxSettings() [also read in src/inbox/ReplyPanel.tsx]
src/orders/summary/OrderSummary.tsx:2:   const { data: order } = useOrder(id) [also read in src/orders/OrderPage.tsx]
src/profile/ProfileCard.tsx:2:   const { data } = useProfile() [also read in src/profile/Header.tsx]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/inbox/MailboxField.tsx b/src/inbox/MailboxField.tsx
new file mode 100644
--- /dev/null
+++ b/src/inbox/MailboxField.tsx
@@ -0,0 +1,4 @@
+export const MailboxField = () => {
+  const { data } = useInboxSettings()
+  return <Select value={data?.mailboxId} />
+}
diff --git a/src/orders/summary/OrderSummary.tsx b/src/orders/summary/OrderSummary.tsx
new file mode 100644
--- /dev/null
+++ b/src/orders/summary/OrderSummary.tsx
@@ -0,0 +1,4 @@
+export const OrderSummary = ({ id }: Props) => {
+  const { data: order } = useOrder(id)
+  return <Total value={order?.total} />
+}
diff --git a/src/profile/ProfileCard.tsx b/src/profile/ProfileCard.tsx
new file mode 100644
--- /dev/null
+++ b/src/profile/ProfileCard.tsx
@@ -0,0 +1,7 @@
+export const ProfileCard = () => {
+  const { data } = useProfile()
+  const [open, setOpen] = useToggle()
+  const { data: plans } = usePlans()
+  const { data: avatar } = useAvatar()
+  return <Card title={data?.name} />
+}
diff --git a/src/billing/InvoiceCard.tsx b/src/billing/InvoiceCard.tsx
new file mode 100644
--- /dev/null
+++ b/src/billing/InvoiceCard.tsx
@@ -0,0 +1,4 @@
+export const InvoiceCard = ({ id }: Props) => {
+  const { data } = useInvoice(id)
+  return <Amount value={data?.total} />
+}
KC_FIXTURE_EOF
write_file 'repo/src/inbox/useInboxSettings.ts' <<'KC_FIXTURE_EOF'
export const useInboxSettings = () =>
  useQuery({ queryKey: ['inbox-settings'], queryFn: fetchInboxSettings })
KC_FIXTURE_EOF
write_file 'repo/src/inbox/ReplyPanel.tsx' <<'KC_FIXTURE_EOF'
export const ReplyPanel = () => {
  const { data } = useInboxSettings()
  return <MailboxField />
}
KC_FIXTURE_EOF
write_file 'repo/src/inbox/MailboxField.tsx' <<'KC_FIXTURE_EOF'
export const MailboxField = () => {
  const { data } = useInboxSettings()
  return <Select value={data?.mailboxId} />
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/__mocks__/useOrder.ts' <<'KC_FIXTURE_EOF'
export function useOrder() {
  return { data: { id: 'order-1', total: 120 } }
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/useOrder.ts' <<'KC_FIXTURE_EOF'
export function useOrder(id: string) {
  return useApiQuery({ queryKey: ['order', id], queryFn: () => getOrder(id) })
}

export function useOrderStatuses() {
  return useApiQuery({ queryKey: ['order-statuses'], queryFn: getStatuses, staleTime: 3_600_000 })
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPage.tsx' <<'KC_FIXTURE_EOF'
export const OrderPage = ({ id }: Props) => {
  const { data } = useOrder(id)
  return <OrderSummary id={id} />
}
KC_FIXTURE_EOF
write_file 'repo/src/orders/summary/OrderSummary.tsx' <<'KC_FIXTURE_EOF'
export const OrderSummary = ({ id }: Props) => {
  const { data: order } = useOrder(id)
  return <Total value={order?.total} />
}
KC_FIXTURE_EOF
write_file 'repo/src/profile/useProfile.ts' <<'KC_FIXTURE_EOF'
export const useProfile = () => useSWR('/me', fetcher)
KC_FIXTURE_EOF
write_file 'repo/src/profile/Header.tsx' <<'KC_FIXTURE_EOF'
export const Header = () => {
  const { data } = useProfile()
  const { data: avatar } = useAvatar()
  return <Avatar src={avatar?.url} />
}
KC_FIXTURE_EOF
write_file 'repo/src/profile/ProfileCard.tsx' <<'KC_FIXTURE_EOF'
export const ProfileCard = () => {
  const { data } = useProfile()
  const [open, setOpen] = useToggle()
  const { data: plans } = usePlans()
  const { data: avatar } = useAvatar()
  return <Card title={data?.name} />
}
KC_FIXTURE_EOF
write_file 'repo/src/profile/useAvatar.ts' <<'KC_FIXTURE_EOF'
export const useAvatar = () => useSWR('/me/avatar', fetcher, { dedupingInterval: 600_000 })
KC_FIXTURE_EOF
write_file 'repo/src/billing/useInvoice.ts' <<'KC_FIXTURE_EOF'
export function useInvoice(id: string) {
  return useQuery({ queryKey: ['invoice', id], queryFn: () => getInvoice(id) })
}
KC_FIXTURE_EOF
write_file 'repo/src/billing/InvoiceCard.tsx' <<'KC_FIXTURE_EOF'
export const InvoiceCard = ({ id }: Props) => {
  const { data } = useInvoice(id)
  return <Amount value={data?.total} />
}
KC_FIXTURE_EOF
write_file 'repo/src/profile/useToggle.ts' <<'KC_FIXTURE_EOF'
export const useToggle = () => useState(false)
KC_FIXTURE_EOF
write_file 'repo/src/profile/usePlans.ts' <<'KC_FIXTURE_EOF'
export const usePlans = () =>
  useQuery({ queryKey: ['plans'], queryFn: fetchPlans, ...STATIC_DATA })
KC_FIXTURE_EOF
write_file 'repo/src/profile/PlanBadge.tsx' <<'KC_FIXTURE_EOF'
export const PlanBadge = () => {
  const { data } = usePlans()
  const [open, setOpen] = useToggle()
  return <Badge label={data?.[0]?.name} />
}
KC_FIXTURE_EOF

# The same diff, but the app's query client marks data fresh by default: a second caller reads the cache.
fixture repeated-reads.fresh-defaults
copy_fixture repeated-reads
write_file -e 'expected.txt'
write_file 'repo/src/queryClient.ts' <<'KC_FIXTURE_EOF'
export const queryClient = new QueryClient({
  defaultOptions: { queries: { staleTime: 60_000 } }
})
KC_FIXTURE_EOF

# The same diff, where only a test helper's query client marks data fresh: it does not speak for the app.
fixture repeated-reads.test-client
copy_fixture repeated-reads
write_file 'repo/src/queryClient.ts' <<'KC_FIXTURE_EOF'
export const queryClient = new QueryClient({
  defaultOptions: { queries: { refetchOnWindowFocus: false } }
})
KC_FIXTURE_EOF
write_file 'repo/src/test-utils/queryClient.ts' <<'KC_FIXTURE_EOF'
export const createTestQueryClient = () =>
  new QueryClient({ defaultOptions: { queries: { retry: false, staleTime: Infinity } } })
KC_FIXTURE_EOF

# A tooltip around a child that cannot take focus (text, span, Typography) is a hit; a wrapped button,
# a span with tabIndex, a component child, an expression child and a title prop holding a button are not.
fixture tooltip-focus
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/shop/StockNote.tsx:3:       <Tooltip title="Counted at 9am"> [tooltip child is not focusable]
src/shop/StockNote.tsx:11:       <Tooltip title="Reserved by open carts"><span>Reserved</span></Tooltip> [tooltip child is not focusable]
src/shop/StockNote.tsx:13:       <Tooltip [tooltip child is not focusable]
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/shop/StockNote.tsx b/src/shop/StockNote.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/shop/StockNote.tsx
@@ -0,0 +1,31 @@
+export const StockNote = ({ item, children }: Props) => (
+  <>
+      <Tooltip title="Counted at 9am">
+        In stock
+      </Tooltip>
+      <Tooltip title="Refresh">
+        <IconButton onClick={refresh}>
+          <RefreshIcon />
+        </IconButton>
+      </Tooltip>
+      <Tooltip title="Reserved by open carts"><span>Reserved</span></Tooltip>
+      <Tooltip title="Sold today">{children}</Tooltip>
+      <Tooltip
+        title={<Button onClick={undo}>Undo</Button>}
+      >
+        <Typography>Last sale</Typography>
+      </Tooltip>
+      <Tooltip title="Backordered">
+        <span tabIndex={0}>Backordered</span>
+      </Tooltip>
+      <Tooltip title="Supplier">
+        <SupplierBadge id={item.supplierId} />
+      </Tooltip>
+  </>
+)
KC_FIXTURE_EOF
write_file 'repo/src/shop/StockNote.tsx' <<'KC_FIXTURE_EOF'
export const StockNote = ({ item, children }: Props) => (
  <>
      <Tooltip title="Counted at 9am">
        In stock
      </Tooltip>
      <Tooltip title="Refresh">
        <IconButton onClick={refresh}>
          <RefreshIcon />
        </IconButton>
      </Tooltip>
      <Tooltip title="Reserved by open carts"><span>Reserved</span></Tooltip>
      <Tooltip title="Sold today">{children}</Tooltip>
      <Tooltip
        title={<Button onClick={undo}>Undo</Button>}
      >
        <Typography>Last sale</Typography>
      </Tooltip>
      <Tooltip title="Backordered">
        <span tabIndex={0}>Backordered</span>
      </Tooltip>
      <Tooltip title="Supplier">
        <SupplierBadge id={item.supplierId} />
      </Tooltip>
  </>
)
KC_FIXTURE_EOF

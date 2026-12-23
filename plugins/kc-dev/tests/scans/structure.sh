# shellcheck shell=bash
# The structure sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture component-file-exports
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget-table.tsx:12: export const useWidgetSort = (key: SortKey) => key
src/widget-table.tsx:13: export function formatPrice(cents: number) {
src/widget-table.tsx:16: export const PAGE_SIZE = 20
src/widget-table.tsx:17: export const sortLabels = { name: 'Name' }
src/widget-table.tsx:18: export const Direction = { Asc: 'asc', Desc: 'desc' }
src/widget-table.tsx:19: export enum Mode {
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/page.tsx b/src/page.tsx
new file mode 100644
index 0000000..94a6e29
--- /dev/null
+++ b/src/page.tsx
@@ -0,0 +1,2 @@
+export const revalidate = 60
+export default function Page() { return <main /> }
diff --git a/src/widget-table.test.tsx b/src/widget-table.test.tsx
new file mode 100644
index 0000000..571c93b
--- /dev/null
+++ b/src/widget-table.test.tsx
@@ -0,0 +1 @@
+export const buildWidget = () => ({})
diff --git a/src/widget-table.ts b/src/widget-table.ts
new file mode 100644
index 0000000..7763acb
--- /dev/null
+++ b/src/widget-table.ts
@@ -0,0 +1 @@
+export const sortWidgets = () => []
diff --git a/src/widget-table.tsx b/src/widget-table.tsx
new file mode 100644
index 0000000..c2fd67f
--- /dev/null
+++ b/src/widget-table.tsx
@@ -0,0 +1,22 @@
+export interface WidgetTableProps {
+  widgets: Widget[]
+}
+export type SortKey = 'name' | 'price'
+export const WidgetTable = ({ widgets }: WidgetTableProps) => <table />
+export function WidgetTableHead() {
+  return <thead />
+}
+export const WidgetRow = memo(function WidgetRow() {
+  return <tr />
+})
+export const useWidgetSort = (key: SortKey) => key
+export function formatPrice(cents: number) {
+  return cents / 100
+}
+export const PAGE_SIZE = 20
+export const sortLabels = { name: 'Name' }
+export const Direction = { Asc: 'asc', Desc: 'desc' }
+export enum Mode {
+  Edit = 'edit',
+}
+export default WidgetTable
KC_FIXTURE_EOF

fixture crowded-folders
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/orders/GiftNote.tsx:1: src/orders holds 15 files after the diff, 3 of them new; group the new unit in a folder named after it
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/orders/GiftNote.tsx b/src/orders/GiftNote.tsx
new file mode 100644
--- /dev/null
+++ b/src/orders/GiftNote.tsx
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/orders/useGiftNote.ts b/src/orders/useGiftNote.ts
new file mode 100644
--- /dev/null
+++ b/src/orders/useGiftNote.ts
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/orders/GiftNote.test.tsx b/src/orders/GiftNote.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/orders/GiftNote.test.tsx
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/shop/Banner.tsx b/src/shop/Banner.tsx
new file mode 100644
--- /dev/null
+++ b/src/shop/Banner.tsx
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/shop/useBanner.ts b/src/shop/useBanner.ts
new file mode 100644
--- /dev/null
+++ b/src/shop/useBanner.ts
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/shop/Banner.test.tsx b/src/shop/Banner.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/shop/Banner.test.tsx
@@ -0,0 +1,1 @@
+export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/orders/GiftNote.test.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/orders/GiftNote.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart1.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart1 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart10.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart10 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart11.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart11 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart2.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart2 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart3.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart3 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart4.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart4 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart5.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart5 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart6.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart6 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart7.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart7 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart8.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart8 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/OrderPart9.tsx' <<'KC_FIXTURE_EOF'
export const OrderPart9 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/orders/notes.md' <<'KC_FIXTURE_EOF'
not code
KC_FIXTURE_EOF
write_file 'repo/src/orders/useGiftNote.ts' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/shop/Banner.test.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/shop/Banner.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/shop/useBanner.ts' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF

fixture crowded-folders.boundary
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/cart/CartNote.tsx:1: src/cart holds 13 files after the diff, 3 of them new; group the new unit in a folder named after it
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/billing/BillNote.tsx b/src/billing/BillNote.tsx
new file mode 100644
--- /dev/null
+++ b/src/billing/BillNote.tsx
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/billing/useBillNote.ts b/src/billing/useBillNote.ts
new file mode 100644
--- /dev/null
+++ b/src/billing/useBillNote.ts
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/billing/BillNote.test.tsx b/src/billing/BillNote.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/billing/BillNote.test.tsx
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/cart/CartNote.tsx b/src/cart/CartNote.tsx
new file mode 100644
--- /dev/null
+++ b/src/cart/CartNote.tsx
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/cart/useCartNote.ts b/src/cart/useCartNote.ts
new file mode 100644
--- /dev/null
+++ b/src/cart/useCartNote.ts
@@ -0,0 +1,1 @@
+export const x = 1
diff --git a/src/cart/CartNote.test.tsx b/src/cart/CartNote.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/cart/CartNote.test.tsx
@@ -0,0 +1,1 @@
+export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/billing/BillNote.test.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/billing/BillNote.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice1.tsx' <<'KC_FIXTURE_EOF'
export const Invoice1 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice2.tsx' <<'KC_FIXTURE_EOF'
export const Invoice2 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice3.tsx' <<'KC_FIXTURE_EOF'
export const Invoice3 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice4.tsx' <<'KC_FIXTURE_EOF'
export const Invoice4 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice5.tsx' <<'KC_FIXTURE_EOF'
export const Invoice5 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice6.tsx' <<'KC_FIXTURE_EOF'
export const Invoice6 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice7.tsx' <<'KC_FIXTURE_EOF'
export const Invoice7 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice8.tsx' <<'KC_FIXTURE_EOF'
export const Invoice8 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/Invoice9.tsx' <<'KC_FIXTURE_EOF'
export const Invoice9 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/billing/useBillNote.ts' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/cart/CartNote.test.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/cart/CartNote.tsx' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item1.tsx' <<'KC_FIXTURE_EOF'
export const Item1 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item10.tsx' <<'KC_FIXTURE_EOF'
export const Item10 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item2.tsx' <<'KC_FIXTURE_EOF'
export const Item2 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item3.tsx' <<'KC_FIXTURE_EOF'
export const Item3 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item4.tsx' <<'KC_FIXTURE_EOF'
export const Item4 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item5.tsx' <<'KC_FIXTURE_EOF'
export const Item5 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item6.tsx' <<'KC_FIXTURE_EOF'
export const Item6 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item7.tsx' <<'KC_FIXTURE_EOF'
export const Item7 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item8.tsx' <<'KC_FIXTURE_EOF'
export const Item8 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/Item9.tsx' <<'KC_FIXTURE_EOF'
export const Item9 = () => null
KC_FIXTURE_EOF
write_file 'repo/src/cart/useCartNote.ts' <<'KC_FIXTURE_EOF'
export const x = 1
KC_FIXTURE_EOF

fixture default-exports
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/shop/Card.tsx:3: export default Card
src/shop/LabelAboveField.tsx:2: export default function LabelAboveField() { return null }
src/shop/Tag.tsx:2: export { Tag as default }
src/shop/index.ts:1: export { default } from './LabelAboveField'
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/shop/LabelAboveField.tsx b/src/shop/LabelAboveField.tsx
new file mode 100644
--- /dev/null
+++ b/src/shop/LabelAboveField.tsx
@@ -0,0 +1,2 @@
+export const labelGap = 4
+export default function LabelAboveField() { return null }
diff --git a/src/shop/index.ts b/src/shop/index.ts
new file mode 100644
--- /dev/null
+++ b/src/shop/index.ts
@@ -0,0 +1,1 @@
+export { default } from './LabelAboveField'
diff --git a/src/shop/Tag.tsx b/src/shop/Tag.tsx
new file mode 100644
--- /dev/null
+++ b/src/shop/Tag.tsx
@@ -0,0 +1,2 @@
+const Tag = () => null
+export { Tag as default }
diff --git a/src/shop/Badge.tsx b/src/shop/Badge.tsx
new file mode 100644
--- /dev/null
+++ b/src/shop/Badge.tsx
@@ -0,0 +1,1 @@
+export const Badge = () => null
diff --git a/src/app/page.tsx b/src/app/page.tsx
new file mode 100644
--- /dev/null
+++ b/src/app/page.tsx
@@ -0,0 +1,1 @@
+export default function Page() { return null }
diff --git a/vite.config.ts b/vite.config.ts
new file mode 100644
--- /dev/null
+++ b/vite.config.ts
@@ -0,0 +1,1 @@
+export default {}
diff --git a/src/shop/Card.tsx b/src/shop/Card.tsx
--- a/src/shop/Card.tsx
+++ b/src/shop/Card.tsx
@@ -1,2 +1,3 @@
 export const Card = () => null
+export const cardSize = 4
 export default Card
KC_FIXTURE_EOF
write_file 'repo/src/shop/Card.tsx' <<'KC_FIXTURE_EOF'
export const Card = () => null
export const cardSize = 4
export default Card
KC_FIXTURE_EOF
write_file 'repo/src/shop/Other.tsx' <<'KC_FIXTURE_EOF'
export default function Other() { return null }
KC_FIXTURE_EOF

fixture misplaced-modules
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/components/format-price.ts:1: non-component module under components/, likely a util, type, or context
src/components/use-widget.ts:1: hook under components/, belongs with hooks
src/components/widget-context.tsx:2: export const WidgetContext = createContext(null)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/components/widget-context.tsx b/src/components/widget-context.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/components/widget-context.tsx
@@ -0,0 +1,2 @@
+import { createContext } from 'react'
+export const WidgetContext = createContext(null)
diff --git a/src/components/use-widget.ts b/src/components/use-widget.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/components/use-widget.ts
@@ -0,0 +1,1 @@
+export const useWidget = () => null
diff --git a/src/components/widget-card.tsx b/src/components/widget-card.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/components/widget-card.tsx
@@ -0,0 +1,1 @@
+export const WidgetCard = () => null
diff --git a/src/components/index.ts b/src/components/index.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/components/index.ts
@@ -0,0 +1,1 @@
+export { WidgetCard } from './widget-card'
diff --git a/src/hooks/use-gadget.ts b/src/hooks/use-gadget.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/hooks/use-gadget.ts
@@ -0,0 +1,1 @@
+export const useGadget = () => null
diff --git a/src/components/old-helper.ts b/src/components/old-helper.ts
deleted file mode 100644
index 1111111..0000000
--- a/src/components/old-helper.ts
+++ /dev/null
@@ -1,1 +0,0 @@
-export const old = 1
KC_FIXTURE_EOF
write_file 'untracked.txt' <<'KC_FIXTURE_EOF'
src/components/format-price.ts
KC_FIXTURE_EOF
write_file 'repo/src/components/format-price.ts' <<'KC_FIXTURE_EOF'
export const formatPrice = (n: number) => `$${n}`
KC_FIXTURE_EOF
write_file 'repo/src/components/index.ts' <<'KC_FIXTURE_EOF'
export { WidgetCard } from './widget-card'
KC_FIXTURE_EOF
write_file 'repo/src/components/use-widget.ts' <<'KC_FIXTURE_EOF'
export const useWidget = () => null
KC_FIXTURE_EOF
write_file 'repo/src/components/widget-card.tsx' <<'KC_FIXTURE_EOF'
export const WidgetCard = () => null
KC_FIXTURE_EOF
write_file 'repo/src/components/widget-context.tsx' <<'KC_FIXTURE_EOF'
import { createContext } from 'react'
export const WidgetContext = createContext(null)
KC_FIXTURE_EOF
write_file 'repo/src/hooks/use-gadget.ts' <<'KC_FIXTURE_EOF'
export const useGadget = () => null
KC_FIXTURE_EOF

fixture nested-ifs
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/pick.ts:3:     if (b) {
src/pick.ts:12:     if (a && b) return 4
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/pick.ts b/src/pick.ts
index 1111111..2222222 100644
--- a/src/pick.ts
+++ b/src/pick.ts
@@ -1,3 +1,6 @@
 export const pick = (a: boolean, b: boolean) => {
   if (a) {
+    if (b) {
+      return 1
+    }
   }
@@ -6,3 +9,5 @@
   } else if (b) {
     return 3
+  } else {
+    if (a && b) return 4
   }
KC_FIXTURE_EOF
write_file 'repo/src/pick.ts' <<'KC_FIXTURE_EOF'
export const pick = (a: boolean, b: boolean) => {
  if (a) {
    if (b) {
      return 1
    }
  }
  if (a) {
    return 2
  } else if (b) {
    return 3
  } else {
    if (a && b) return 4
  }
  return 0
}
KC_FIXTURE_EOF

fixture switch-else-if-iife
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/provider-form.tsx:1: switch (providerKind) {
src/provider-form.tsx:2: } else if (flagB) {
src/provider-form.tsx:3: }else if(flagC) {
src/provider-form.tsx:4: const title = (() => {
src/provider-form.tsx:5: const load = (async () => {
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/provider-form.tsx b/src/provider-form.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/provider-form.tsx
@@ -0,0 +1,9 @@
+switch (providerKind) {
+} else if (flagB) {
+}else if(flagC) {
+const title = (() => {
+const load = (async () => {
+const switchLabel = t('switch')
+const handle = () => onSwitch(value)
+const Form = () => null
+} else {
KC_FIXTURE_EOF

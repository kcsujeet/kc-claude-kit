# shellcheck shell=bash
# The staff-frontend-engineer sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture drilled-props
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
web/OrderDrawer.tsx:11:         hasUnsavedNotes={hasUnsavedNotes}
web/OrderFooter.tsx:21:       hasUnsavedNotes={hasUnsavedNotes}
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/web/OrderDrawer.tsx b/web/OrderDrawer.tsx
--- a/web/OrderDrawer.tsx
+++ b/web/OrderDrawer.tsx
@@ -10,2 +10,5 @@ export const OrderDrawer = () => {
       <OrderFooter
+        hasUnsavedNotes={hasUnsavedNotes}
+        onClose={handleClose}
+        onSave={handleSave}
       />
diff --git a/web/OrderFooter.tsx b/web/OrderFooter.tsx
--- a/web/OrderFooter.tsx
+++ b/web/OrderFooter.tsx
@@ -20,2 +20,4 @@ export const OrderFooter = ({ hasUnsavedNotes }: OrderFooterProps) => (
     <OrderActions
+      hasUnsavedNotes={hasUnsavedNotes}
+      onSave={handleSave}
     />
diff --git a/web/OrderSummary.vue b/web/OrderSummary.vue
--- a/web/OrderSummary.vue
+++ b/web/OrderSummary.vue
@@ -5,1 +5,2 @@
   <div>
+    <OrderTotals :currency="currency" />
diff --git a/web/OrderPage.test.tsx b/web/OrderPage.test.tsx
--- a/web/OrderPage.test.tsx
+++ b/web/OrderPage.test.tsx
@@ -3,1 +3,2 @@
   render(
+    <OrderFooter hasUnsavedNotes={hasUnsavedNotes} />
KC_FIXTURE_EOF

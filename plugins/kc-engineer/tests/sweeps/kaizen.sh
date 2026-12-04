# shellcheck shell=bash
# The kaizen sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture unit-surface-growth
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
web/Button.tsx:4:   tone?: string
api/orders.rb:2:   def total(order, currency)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/web/Button.tsx b/web/Button.tsx
--- a/web/Button.tsx
+++ b/web/Button.tsx
@@ -1,8 +1,14 @@
 export interface ButtonProps {
   label: string
   onClick: () => void
+  tone?: string
 }
 
+const defaults = {
+  size: 'big',
+}
+
 export interface ButtonRow {
   id: number
+  width: number
 }
diff --git a/web/Card.tsx b/web/Card.tsx
--- /dev/null
+++ b/web/Card.tsx
@@ -0,0 +1,3 @@
+export interface CardProps {
+  title: string
+}
diff --git a/api/orders.rb b/api/orders.rb
--- a/api/orders.rb
+++ b/api/orders.rb
@@ -1,9 +1,9 @@
 class Orders
-  def total(order)
+  def total(order, currency)
     order.sum
   end
 
-  def tax(order)
+  def tax(order) # rounded
     order.tax
   end
 end
KC_FIXTURE_EOF
write_file 'repo/api/orders.rb' <<'KC_FIXTURE_EOF'
class Orders
  def total(order, currency)
    order.sum
  end

  def tax(order) # rounded
    order.tax
  end
end
KC_FIXTURE_EOF
write_file 'repo/web/Button.tsx' <<'KC_FIXTURE_EOF'
export interface ButtonProps {
  label: string
  onClick: () => void
  tone?: string
}

const defaults = {
  size: 'big',
}

export interface ButtonRow {
  id: number
  width: number
}
KC_FIXTURE_EOF
write_file 'repo/web/Card.tsx' <<'KC_FIXTURE_EOF'
export interface CardProps {
  title: string
}
KC_FIXTURE_EOF

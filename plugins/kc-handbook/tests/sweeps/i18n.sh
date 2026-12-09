# shellcheck shell=bash
# The i18n sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture literal-plural-count
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/shop/nav.tsx:1: const label = t('addOn', { count: 1 })
src/shop/nav.tsx:2: const heading = formatMessage({ id: 'orders' }, { count: 0 })
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/shop/nav.tsx b/src/shop/nav.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/shop/nav.tsx
@@ -0,0 +1,5 @@
+const label = t('addOn', { count: 1 })
+const heading = formatMessage({ id: 'orders' }, { count: 0 })
+const rows = t('orderRows', { count: orders.length })
+const total = t('orderRows', { count })
+const sample = { count: 2 }
diff --git a/src/shop/nav.md b/src/shop/nav.md
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/shop/nav.md
@@ -0,0 +1,1 @@
+t('x', { count: 2 })
KC_FIXTURE_EOF

fixture literal-plural-count.multiline
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/shop/columns.ts:4:     count: 2,
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/shop/columns.ts b/src/shop/columns.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/shop/columns.ts
@@ -0,0 +1,10 @@
+const column = t(
+  'storefronts',
+  {
+    count: 2,
+  },
+)
+const unrelated = { count: 3 }
+const real = t('storefronts', {
+  count: storefronts.length,
+})
KC_FIXTURE_EOF

fixture placeholder-grammar
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
locales/en/plans.json:1:   "planOf": "{name}'s plan",
locales/en/plans.json:2:   "planOfCurly": "{name}’s plan",
locales/en/plans.json:3:   "rank": "You are {count}th in line",
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/locales/en/plans.json b/locales/en/plans.json
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/locales/en/plans.json
@@ -0,0 +1,7 @@
+  "planOf": "{name}'s plan",
+  "planOfCurly": "{name}’s plan",
+  "rank": "You are {count}th in line",
+  "planFor": "The plan for {name}",
+  "greeting": "Hello {name}",
+  "quoted": "Search for '{query}'",
+  "ordinalWord": "{name}stone",
diff --git a/src/plans.json b/src/plans.json
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/plans.json
@@ -0,0 +1,1 @@
+  "planOf": "{name}'s plan",
KC_FIXTURE_EOF
fixture similar-locale-values
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
config/locales/en.yml:6:     refund_title: Refund this order? [similar text at config/locales/en.yml:3 "Refund order"]
public/locales/en/orders.json:3:   "convert": "Mark as shipped", [same text at public/locales/en/common.json:2]
public/locales/en/orders.json:4:   "managerTitle": "Storefront manager", [similar text at public/locales/en/common.json:3 "Storefront manager agent"]
public/locales/en/orders.json:5:   "greeting": "Hello {name}!" [same text at public/locales/en/common.json:4]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/config/locales/en.yml b/config/locales/en.yml
index 1111111..2222222 100644
--- a/config/locales/en.yml
+++ b/config/locales/en.yml
@@ -3,2 +3,4 @@ en:
     refund: Refund order
     cancel: Cancel order
+    note_hint: Shown to the storefront team
+    refund_title: Refund this order?
diff --git a/public/locales/en/orders.json b/public/locales/en/orders.json
new file mode 100644
--- /dev/null
+++ b/public/locales/en/orders.json
@@ -0,0 +1,7 @@
+{
+  "title": "Orders",
+  "convert": "Mark as shipped",
+  "managerTitle": "Storefront manager",
+  "greeting": "Hello {name}!"
+  "empty": "No orders yet"
+}
KC_FIXTURE_EOF
write_file 'repo/config/locales/en.yml' <<'KC_FIXTURE_EOF'
en:
  orders:
    refund: Refund order
    cancel: Cancel order
    note_hint: Shown to the storefront team
    refund_title: Refund this order?
KC_FIXTURE_EOF
write_file 'repo/public/locales/en/common.json' <<'KC_FIXTURE_EOF'
{
  "markAsShipped": "Mark as Shipped.",
  "manager": "Storefront manager agent",
  "welcome": "hello, {customerName}",
  "count": "Orders shipped today"
}
KC_FIXTURE_EOF
write_file 'repo/public/locales/en/orders.json' <<'KC_FIXTURE_EOF'
{
  "title": "Orders",
  "convert": "Mark as shipped",
  "managerTitle": "Storefront manager",
  "greeting": "Hello {name}!"
  "empty": "No orders yet"
}
KC_FIXTURE_EOF
write_file 'repo/src/orders.json' <<'KC_FIXTURE_EOF'
{ "markAsShipped": "Mark as shipped" }
KC_FIXTURE_EOF

# A word in another form ("Tracking" for "Track") still matches, and the closest match is listed first
# even when three looser ones come before it in the file.
fixture similar-locale-values.ranked
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
public/locales/en/refunds.json:2:   "trackEveryRefund": "Track every refund" [similar text at public/locales/en/payments.json:5 "Refund tracking", similar text at public/locales/en/payments.json:4 "Every refund appears on the monthly statement for the store", similar text at public/locales/en/payments.json:2 "Every refund request is reviewed by a person within a day"]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/public/locales/en/refunds.json b/public/locales/en/refunds.json
new file mode 100644
--- /dev/null
+++ b/public/locales/en/refunds.json
@@ -0,0 +1,3 @@
+{
+  "trackEveryRefund": "Track every refund"
+}
KC_FIXTURE_EOF
write_file 'repo/public/locales/en/payments.json' <<'KC_FIXTURE_EOF'
{
  "a": "Every refund request is reviewed by a person within a day",
  "b": "Refunds every week go out on Friday after the review",
  "c": "Every refund appears on the monthly statement for the store",
  "d": "Refund tracking"
}
KC_FIXTURE_EOF
write_file 'repo/public/locales/en/refunds.json' <<'KC_FIXTURE_EOF'
{
  "trackEveryRefund": "Track every refund"
}
KC_FIXTURE_EOF

# Word forms: -ies to -y, -es, -ed, -ing and a lone -e, a stem kept at three letters or more, a
# stopword dropped before stemming; a file nested below its language folder is compared with the
# whole locale tree.
fixture similar-locale-values.word-forms
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
locales/en/features/notes.json:2:   "savedNotes": "Saved notes", [similar text at locales/en/common.json:2 "Note saving"]
locales/en/features/notes.json:3:   "copiesMade": "Copies made", [similar text at locales/en/common.json:3 "Copy made"]
locales/en/features/notes.json:4:   "usesLeft": "Uses left" [similar text at locales/en/common.json:4 "Use left"]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/locales/en/features/notes.json b/locales/en/features/notes.json
new file mode 100644
--- /dev/null
+++ b/locales/en/features/notes.json
@@ -0,0 +1,5 @@
+{
+  "savedNotes": "Saved notes",
+  "copiesMade": "Copies made",
+  "usesLeft": "Uses left"
+}
KC_FIXTURE_EOF
write_file 'repo/locales/en/features/notes.json' <<'KC_FIXTURE_EOF'
{
  "savedNotes": "Saved notes",
  "copiesMade": "Copies made",
  "usesLeft": "Uses left"
}
KC_FIXTURE_EOF
write_file 'repo/locales/en/common.json' <<'KC_FIXTURE_EOF'
{
  "noteSaving": "Note saving",
  "copyMade": "Copy made",
  "useLeft": "Use left"
}
KC_FIXTURE_EOF
write_file 'repo/locales/fr/common.json' <<'KC_FIXTURE_EOF'
{
  "savedNotes": "Saved notes"
}
KC_FIXTURE_EOF

# A new message that fills an existing message's template: every content word of a message with a
# placeholder, and a placeholder of its own (a rich-text tag counts as one). Two shared words can never
# be reached by a one-word template, so this is its own match. A one-word message with no placeholder
# ("Shipped") is not a template, and a message missing a word of the template is not a match.
fixture similar-locale-values.template
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
locales/en/orders.json:3:   "shippedArrives": "Shipped, arrives about <time></time>", [similar text at locales/en/common.json:3 "Shipped on {date}"]
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/locales/en/orders.json b/locales/en/orders.json
--- a/locales/en/orders.json
+++ b/locales/en/orders.json
@@ -1,4 +1,6 @@
 {
   "orderTotal": "Order total",
+  "shippedArrives": "Shipped, arrives about <time></time>",
+  "packedBy": "Packed by <name></name>",
   "orderNumber": "Order number"
 }
KC_FIXTURE_EOF
write_file 'repo/locales/en/orders.json' <<'KC_FIXTURE_EOF'
{
  "orderTotal": "Order total",
  "shippedArrives": "Shipped, arrives about <time></time>",
  "packedBy": "Packed by <name></name>",
  "orderNumber": "Order number"
}
KC_FIXTURE_EOF
write_file 'repo/locales/en/common.json' <<'KC_FIXTURE_EOF'
{
  "shipped": "Shipped",
  "shippedOn": "Shipped on {date}",
  "packedAndWrapped": "Packed and wrapped by {name}"
}
KC_FIXTURE_EOF

# A repo root that is not a git work tree: nothing is tracked, so there is nothing to compare with.
fixture similar-locale-values.not-git
write_file -e 'expected.txt'
write_file -e 'not-git'
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/locales/en/common.json b/locales/en/common.json
--- a/locales/en/common.json
+++ b/locales/en/common.json
@@ -1,3 +1,4 @@
 {
+  "archiveOrder": "Archive order",
   "orderArchive": "Archive the order"
 }
KC_FIXTURE_EOF
write_file 'repo/locales/en/common.json' <<'KC_FIXTURE_EOF'
{
  "archiveOrder": "Archive order",
  "orderArchive": "Archive the order"
}
KC_FIXTURE_EOF

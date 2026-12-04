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

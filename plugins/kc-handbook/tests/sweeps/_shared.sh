# shellcheck shell=bash
# The _shared sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture added-lines
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget.ts:13: const addedA = 3
src/widget.ts:14: const addedB = 4
src/widget.ts:16: ++const leadingPlusText = 6
src/other.ts:1: export const first = 1
src/other.ts:2: export const second = 2
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget.ts b/src/widget.ts
index 1111111..2222222 100644
--- a/src/widget.ts
+++ b/src/widget.ts
@@ -10,4 +12,5 @@ export const widgetLabel = (status: Status) => {
 const kept = 1
-const removed = 2
+const addedA = 3
+const addedB = 4
 const alsoKept = 5
+++const leadingPlusText = 6
diff --git a/src/other.ts b/src/other.ts
new file mode 100644
--- /dev/null
+++ b/src/other.ts
@@ -0,0 +1,2 @@
+export const first = 1
+export const second = 2
KC_FIXTURE_EOF

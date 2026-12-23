#!/usr/bin/env bash
# Tests lib/diff-lines.sh. kc_changed_lines prints both sides, a deleted file's too. kc_added_lines: a removed line and an added line that differ only by a trailing
# comma or trailing whitespace are the old line unchanged, so no scan re-flags it; a line whose text changed too,
# and a truly new line, still print.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
# shellcheck source=../skills/review/scripts/lib/diff-lines.sh
. "$plugin_dir/skills/review/scripts/lib/diff-lines.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
failures=0
expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; failures=$((failures + 1)); fi; }

cat > "$work_dir/comma.diff" <<'KC_EOF'
diff --git a/src/options.ts b/src/options.ts
--- a/src/options.ts
+++ b/src/options.ts
@@ -1,4 +1,6 @@
 const options = {
   readOnlyYes: 'Yes',
-  limit: 10
+  limit: 10,
+  retries: 3,
 }
KC_EOF
expect "a comma after an old line is not reported as added" "src/options.ts	4	  retries: 3," "$(kc_added_lines "$work_dir/comma.diff")"

cat > "$work_dir/space.diff" <<'KC_EOF'
diff --git a/lib/total.rb b/lib/total.rb
--- a/lib/total.rb
+++ b/lib/total.rb
@@ -1,3 +1,3 @@
 def total
-  sum + tax   
+  sum + tax
 end
KC_EOF
expect "trailing whitespace dropped from an old line is not reported as added" "" "$(kc_added_lines "$work_dir/space.diff")"

cat > "$work_dir/changed.diff" <<'KC_EOF'
diff --git a/src/options.ts b/src/options.ts
--- a/src/options.ts
+++ b/src/options.ts
@@ -1,3 +1,3 @@
 const options = {
-  limit: 10
+  limit: 20,
 }
KC_EOF
expect "a line whose text changed as well as its comma still prints" "src/options.ts	2	  limit: 20," "$(kc_added_lines "$work_dir/changed.diff")"

cat > "$work_dir/new.diff" <<'KC_EOF'
diff --git a/src/options.ts b/src/options.ts
--- a/src/options.ts
+++ b/src/options.ts
@@ -1,2 +1,3 @@
 const options = {
+  limit: 10,
 }
KC_EOF
expect "a new line with no old twin still prints" "src/options.ts	2	  limit: 10," "$(kc_added_lines "$work_dir/new.diff")"

cat > "$work_dir/apart.diff" <<'KC_EOF'
diff --git a/src/options.ts b/src/options.ts
--- a/src/options.ts
+++ b/src/options.ts
@@ -1,5 +1,5 @@
 const options = {
-  limit: 10
+  size: 1,
 mid: 1
+  limit: 10,
 }
KC_EOF
expect "an added line after a context line is a new line, not the removed one" "src/options.ts	2	  size: 1,
src/options.ts	4	  limit: 10," "$(kc_added_lines "$work_dir/apart.diff")"

cat > "$work_dir/both.diff" <<'KC_EOF'
diff --git a/src/old.ts b/src/old.ts
deleted file mode 100644
--- a/src/old.ts
+++ /dev/null
@@ -1 +0,0 @@
--- a comment that looks like a header
diff --git a/src/new.ts b/src/new.ts
new file mode 100644
--- /dev/null
+++ b/src/new.ts
@@ -0,0 +1,2 @@
+first
+second
KC_EOF
printf '%s\n' 'diff --git a/notes.txt b/notes.txt' '--- a/notes.txt' '+++ b/notes.txt' '@@ -1 +1,2 @@' \
  '-old' '\ No newline at end of file' '+new' '+last' '\ No newline at end of file' > "$work_dir/no-newline.diff"
expect "the no-newline marker is not counted as a line" "notes.txt	-	old
notes.txt	+	new
notes.txt	+	last" "$(kc_changed_lines "$work_dir/no-newline.diff")"

expect "both sides print, a deleted file under its old path" "src/old.ts	-	-- a comment that looks like a header
src/new.ts	+	first
src/new.ts	+	second" "$(kc_changed_lines "$work_dir/both.diff")"

[ "$failures" -eq 0 ]

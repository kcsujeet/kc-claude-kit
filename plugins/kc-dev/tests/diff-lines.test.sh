#!/usr/bin/env bash
# Tests lib/diff-lines.sh's kc_added_lines: a removed line and an added line that differ only by a trailing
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

[ "$failures" -eq 0 ]

#!/usr/bin/env bash
# Tests the kit-path.sh copies (kc-engineer, kc-process, kc-reviewer, kc-qa): they are identical, and
# kit_plugin_root finds a dependency next to the plugin in a checkout, under the highest version
# in the install cache, and prints nothing when the dependency is not installed.
set -euo pipefail

root=$(cd "$(dirname "$0")/../.." && pwd)
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

copies=(kc-engineer kc-process kc-reviewer kc-qa)
for plugin in "${copies[@]:1}"; do
  if cmp -s "$root/plugins/${copies[0]}/scripts/lib/kit-path.sh" "$root/plugins/$plugin/scripts/lib/kit-path.sh"; then pass "$plugin's copy matches kc-engineer's"; else fail "$plugin's copy differs from kc-engineer's: edit every copy together"; fi
done

# Prints what kit_plugin_root <dep> says from a copy placed at <plugin dir>/scripts/lib.
lookup() {
  local plugin_dir=$1 dep=$2
  bash -c '. "$1/scripts/lib/kit-path.sh"; kit_plugin_root "$2"' _ "$plugin_dir" "$dep" 2>/dev/null || true
}
place_copy() { mkdir -p "$1/scripts/lib"; cp "$root/plugins/kc-process/scripts/lib/kit-path.sh" "$1/scripts/lib/kit-path.sh"; }

# A checkout: plugins/<name> side by side.
place_copy "$work_dir/checkout/plugins/kc-process"
mkdir -p "$work_dir/checkout/plugins/kc-reviewer"
actual=$(lookup "$work_dir/checkout/plugins/kc-process" kc-reviewer)
if [ "$actual" = "$(cd "$work_dir/checkout/plugins/kc-reviewer" && pwd)" ]; then pass "checkout: the plugin next to it"; else fail "checkout: got '$actual'"; fi

# The cache: <marketplace>/<name>/<version>, the highest version wins.
place_copy "$work_dir/cache/mkt/kc-process/1.0.0"
mkdir -p "$work_dir/cache/mkt/kc-reviewer/1.2.0" "$work_dir/cache/mkt/kc-reviewer/1.10.0"
actual=$(lookup "$work_dir/cache/mkt/kc-process/1.0.0" kc-reviewer)
if [ "$actual" = "$(cd "$work_dir/cache/mkt/kc-reviewer/1.10.0" && pwd)" ]; then pass "cache: the highest version"; else fail "cache: got '$actual'"; fi

# Not installed: nothing printed.
actual=$(lookup "$work_dir/cache/mkt/kc-process/1.0.0" kc-qa)
if [ -z "$actual" ]; then pass "absent: nothing printed"; else fail "absent: got '$actual'"; fi

exit "$failures"

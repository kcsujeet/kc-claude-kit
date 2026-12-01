#!/usr/bin/env bash
# Tests scripts/check-dependency-ranges.sh: a caret range the dependency's version meets passes; an old
# major, an old minor under major 0 and a lower patch fail; a range-less dependency is skipped.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/check-dependency-ranges.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passed=0 failed=0
expect_eq() {
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; echo "     expected: $2"; echo "     actual:   $3"; fi
}
write_plugin() {
  mkdir -p "$work_dir/plugins/$1/.claude-plugin"
  printf '{ "name": "%s", "version": "%s", "dependencies": %s }\n' "$1" "$2" "$3" > "$work_dir/plugins/$1/.claude-plugin/plugin.json"
}
run_check() { status=0; output=$(bash "$script" "$work_dir" 2>&1) || status=$?; }

write_plugin base 3.1.4 '[]'
write_plugin early 0.6.1 '[]'
write_plugin user 1.0.0 '[{ "name": "base", "version": "^3.0.0" }, { "name": "early", "version": "^0.6.0" }, { "name": "base" }, { "name": "base", "marketplace": "elsewhere", "version": "^9.0.0" }, { "name": "missing", "version": "^1.0.0" }]'
run_check
expect_eq "met caret ranges, a range-less dependency, another marketplace's plugin and one not in this repo pass" 0 "$status"

write_plugin user 1.0.0 '[{ "name": "base", "version": "^2.8.0" }]'
run_check
expect_eq "a range on the old major fails" 1 "$status"
case "$output" in *"user requires base ^2.8.0, but base is 3.1.4 here"*) found=yes ;; *) found=no ;; esac
expect_eq "it names the plugin, the range and the version" yes "$found"

write_plugin user 1.0.0 '[{ "name": "base", "version": "^2.0.0" }]'
run_check
expect_eq "an old major fails even when its minor is lower" 1 "$status"

write_plugin user 1.0.0 '[{ "name": "early", "version": "^0.5.0" }]'
run_check
expect_eq "under major 0, an older minor fails" 1 "$status"

write_plugin user 1.0.0 '[{ "name": "base", "version": "^3.1.5" }]'
run_check
expect_eq "a lower patch fails" 1 "$status"

write_plugin user 1.0.0 '[{ "name": "base", "version": "^3.0.9" }]'
run_check
expect_eq "a higher minor meets a range with a higher patch" 0 "$status"

status=0; bash "$script" "$work_dir/none" > /dev/null 2>&1 || status=$?
expect_eq "a folder with no plugins is a usage error" 2 "$status"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

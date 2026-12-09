#!/usr/bin/env bash
# Tests scripts/check-hook-modes.sh in a throwaway repo: a hook script run directly must be
# executable in git; one run through `bash <file>` need not be.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/check-hook-modes.sh"
repo=$(mktemp -d)
trap 'rm -rf "$repo"' EXIT
passes=0
failures=0
pass() { echo "ok   $1"; passes=$((passes + 1)); }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
expect() {
  local expectation=$1 label=$2 actual=pass out
  out=$(bash "$script" "$repo" 2>&1) || actual=fail
  if [ "$actual" = "$expectation" ]; then pass "$label"; else fail "$label (expected $expectation, got $actual: $out)"; fi
}

git -C "$repo" init -q
mkdir -p "$repo/plugins/p/hooks" "$repo/plugins/p/scripts"
printf '#!/bin/sh\n' > "$repo/plugins/p/scripts/guard.sh"
printf '#!/bin/sh\n' > "$repo/plugins/p/scripts/via-bash.sh"
cat > "$repo/plugins/p/hooks/hooks.json" <<'JSON'
{"hooks":{"PreToolUse":[{"matcher":"Bash","hooks":[
  {"type":"command","command":"\"${CLAUDE_PLUGIN_ROOT}/scripts/guard.sh\""},
  {"type":"command","command":"bash \"${CLAUDE_PLUGIN_ROOT}/scripts/via-bash.sh\""}]}]}}
JSON
git -C "$repo" add -A
git -C "$repo" update-index --chmod=-x plugins/p/scripts/guard.sh plugins/p/scripts/via-bash.sh
expect fail "a directly run hook script that is not executable fails"
git -C "$repo" update-index --chmod=+x plugins/p/scripts/guard.sh
expect pass "an executable hook script passes; one run through bash may stay non-executable"
git -C "$repo" rm -q -f --cached plugins/p/scripts/guard.sh
expect fail "an untracked hook script fails"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

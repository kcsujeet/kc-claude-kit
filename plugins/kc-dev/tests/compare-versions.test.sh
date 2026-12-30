#!/usr/bin/env bash
# Tests skills/test/scripts/compare-versions.mjs on a small order form: two equal versions differ in nothing, and each fault
# a look at the new version alone would miss is named. It needs Chrome and a folder with Playwright (KC_VIDEO_PLAYWRIGHT,
# default the current folder); without them it is skipped, or fails when KC_VIDEO_TEST_REQUIRED=1.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
script=$(dirname "$tests_dir")/skills/test/scripts/compare-versions.mjs
playwright_dir=${KC_VIDEO_PLAYWRIGHT:-$PWD}
work_dir=$(mktemp -d)
server_pid=""
cleanup() { [ -z "$server_pid" ] || { kill "$server_pid" && wait "$server_pid"; } 2> /dev/null || true; rm -rf "$work_dir"; }
trap cleanup EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

status=0; node "$script" flows.json > /dev/null 2>&1 || status=$?
expect_eq "missing addresses are a usage error" 2 "$status"

# make_page <name> <faults> [<style>]: the old page with something changed.
page=$tests_dir/fixtures/compare-versions/index.html
make_page() { mkdir -p "$work_dir/site/$1"; { echo "<script>window.faults = { $2 }</script>"; cat "$page"; echo "<style>${3:-}</style>"; } > "$work_dir/site/$1/index.html"; }
make_page old ''
make_page same ''
make_page narrow '' '.field { width: 120px }'
make_page cursor '' 'button { cursor: default }'
make_page typing 'typing: true'
make_page saving 'saving: true'
make_page reopening 'reopening: true'
python3 -u -c '
import functools, http.server, sys
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=sys.argv[1]))
print(server.server_address[1])
server.serve_forever()' "$work_dir/site" > "$work_dir/port" &
server_pid=$!
for _ in $(seq 50); do [ -s "$work_dir/port" ] && break; sleep 0.1; done
site="http://127.0.0.1:$(cat "$work_dir/port")"

cat > "$work_dir/flows.json" <<'JSON'
{ "watch": ".field, #save",
  "flows": [{ "name": "order", "path": "index.html",
    "steps": [{ "click": "[aria-label=Size]" }, { "type": "4", "fast": true }, { "type": "2" }, { "click": "#save" }],
    "actions": [{ "click": "[aria-label=Open]" }] }] }
JSON
sed 's/, "fast": true//' "$work_dir/flows.json" > "$work_dir/slow.json"

# compare <version> <flows> [<option>...]: its output, then its exit code.
compare() {
  local version=$1 flows=$2 status=0; shift 2
  node "$script" "$work_dir/$flows.json" --old "$site/old/" --new "$site/$version/" --out "$work_dir/$version-$flows" \
    --playwright-from "$playwright_dir" --sizes 800x600 "$@" 2>&1 || status=$?
  echo "status $status"
}
output=$(compare same flows --random 1)
case "$output" in *"status 2"*|*"browserType.launch"*)
  [ "${KC_VIDEO_TEST_REQUIRED:-}" = 1 ] && { echo "FAIL no browser to test with: $output"; exit 1; }
  echo "SKIP compare-versions.test.sh: no Playwright or Chrome"; exit "$failures" ;;
esac
expect_contains "two equal versions differ in nothing" "0 differences" "$output"
expect_contains "and it passes" "status 0" "$output"

for version in narrow cursor typing saving; do compare "$version" slow > "$work_dir/$version.said" & pids="${pids:-} $!"; done
compare typing flows > "$work_dir/fast.said" & pids="$pids $!"
compare reopening flows > "$work_dir/once.said" & pids="$pids $!"
compare reopening slow --random 1 > "$work_dir/reopening.said" & pids="$pids $!"
for pid in $pids; do wait "$pid"; done
expect_contains "a narrower field is named" 'order 800x600: opened: div#1: box "8 8 216' "$(cat "$work_dir/narrow.said")"
expect_contains "and it fails" "status 1" "$(cat "$work_dir/narrow.said")"
expect_contains "a cursor is named" 'cursor "pointer" -> "default"' "$(cat "$work_dir/cursor.said")"
expect_contains "a fault halfway through typing is named" 'step 2, type 4: div#1 > p1: text "sizes from 4" -> "none"' "$(cat "$work_dir/typing.said")"
expect_contains "a fast step is not measured" "0 differences" "$(cat "$work_dir/fast.said")"
expect_contains "what would be saved is compared" 'writes: "POST /orders {"size":"42"}" -> "POST /orders {"size":""}"' "$(cat "$work_dir/saving.said")"
expect_contains "a fault after three clicks is not in the steps" "0 differences" "$(cat "$work_dir/once.said")"
expect_contains "a random sequence finds it, with its seed" 'seed 1: click [aria-label=Open], click [aria-label=Open], click [aria-label=Open]: div#1 > p1: text "S M L" -> ""' "$(cat "$work_dir/reopening.said")"
expect_eq "both versions are pictured" "yes" "$([ -s "$work_dir/narrow-slow/D1-old.png" ] && [ -s "$work_dir/narrow-slow/D1-new.png" ] && echo yes || echo no)"

exit "$failures"

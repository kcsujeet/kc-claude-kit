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
# shellcheck disable=SC2329 # the trap calls it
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
make_page tabbing 'tabbing: true'
make_page crashing 'crashing: true'
make_page reopening 'reopening: true'
make_page late 'late: true'
make_page twice 'savingTwice: true'
make_page printing 'printing: true'
make_page drawn 'upload: true' '.field { background: url(icon.png) }'
make_page redrawn 'upload: true' '.field { background: url(icon.png) }'
make_page polling 'polling: true'
make_page extra 'extra: true'
make_page flicker 'flicker: true'
make_page loading 'loading: true'
make_page icon '' '.field button::after { content: "x" }'
make_page dark '' '@media (prefers-color-scheme: dark) { .field { width: 120px } }'
make_page empty '' '</style><script>document.querySelectorAll(".field, #save").forEach((part) => part.remove())</script><style>'
python3 -u -c '
import functools, http.server, sys, time
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        if self.path == "/slow": time.sleep(60)
        super().do_GET()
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
write_flow() { printf '{ "watch": "%s", "flows": [{ "name": "order", "path": "index.html", "ready": "body", "steps": [%s] }] }' "$2" "$3" > "$work_dir/$1.json"; }
write_flow print .field '{ "click": "#print" }'
write_flow save .field '{ "click": "#save" }'
write_flow nothing .fild ''
write_flow gone .field '{ "click": "#gone" }, { "click": "#save" }'
write_flow see .field '{ "type": "x" }, { "see": "text=sizes from x" }, { "click": "#save" }'
write_flow held .field '{ "click": "#save" }, { "see": "[data-answer=\"422\"]" }'
write_flow sent .field '{ "click": "#save" }, { "see": "[data-answer=\"501\"]" }'
write_flow state .field '{ "click": "input" }, { "type": "4" }, { "see": "text=none" }'
write_flow between .field '{ "click": "#save" }, { "click": "[aria-label=Open]" }'
write_flow opens .field '{ "click": "[aria-label=Open]" }, { "click": "[aria-label=Open]" }, { "click": "[aria-label=Open]" }'
write_flow click .field '{ "click": "[aria-label=Size]" }, { "type": "4" }'
sed 's/"steps": \[{ "click": "\[aria-label=Size\]" }, /"ways": [[{ "click": "[aria-label=Size]" }], [{ "press": "Tab" }]], "steps": [/' "$work_dir/click.json" > "$work_dir/ways.json"
sed 's/"steps"/"ways": [], "steps"/' "$work_dir/click.json" > "$work_dir/no-ways.json"
for wrong in false null '[[null]]'; do sed "s/\"steps\"/\"ways\": $wrong, \"steps\"/" "$work_dir/click.json" > "$work_dir/ways-$wrong.json"; done
sed 's/"ways"/"way"/' "$work_dir/ways.json" > "$work_dir/misspelled.json"
write_flow total .field '{ "see": ".total" }'
write_flow broken .field '{ "see": "[[x" }'
write_flow wrong .field '{ "clik": "#save" }'

# compare <version> <flows> [<option>...]: its output, then its exit code.
compare() {
  local version=$1 flows=$2 status=0; shift 2
  node "$script" "$work_dir/$flows.json" --old "$site/${old:-old}/" --new "$site/$version/${query:-}" --out "$work_dir/$version-$flows" \
    --playwright-from "$playwright_dir" --sizes 800x600 "$@" 2>&1 || status=$?
  echo "status $status"
}
output=$(compare same flows --random 1)
case "$output" in *"no browser started"*|*"Playwright not found"*)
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
expect_eq "a difference that stays is named once for each part" 2 "$(grep -c 'cursor "pointer" -> "default"' "$work_dir/cursor.said")"
expect_contains "a difference at rest does not end the steps" "5 steps" "$(cat "$work_dir/narrow.said")"
expect_eq "both versions are pictured" "yes" "$([ -s "$work_dir/narrow-slow/D1-old.png" ] && [ -s "$work_dir/narrow-slow/D1-new.png" ] && echo yes || echo no)"


cp "$work_dir/slow.json" "$work_dir/save-flag.json"
cp "$work_dir/slow.json" "$work_dir/save-query.json"
cp "$work_dir/save.json" "$work_dir/save-time.json"
pids=""
# run <name> <compare arguments>: in the background, its output in <name>.said.
run() { local name=$1; shift; compare "$@" > "$work_dir/$name.said" & pids="$pids $!"; }
said() { cat "$work_dir/$1.said"; }
run late late save
run twice twice save
run printing printing print
run loading loading save
run icon icon save
run light dark save
run dark-theme dark held --dark
run nothing same nothing
run gone same gone
run see same see
run one-way tabbing click
run ways tabbing ways
run ways-alike same ways
run crashing crashing ways --random 0
run held same held
run sent same sent --allow-writes
run reads saving slow --reads /orders
run flag same save-flag --new-storage flag=1
old=drawn; run drawn redrawn save; unset old
query='?version=2'; run query same save-query; unset query
printf '{ "origins": [{ "origin": "%s", "localStorage": [{ "name": "flag", "value": "1" }] }] }' "$site" > "$work_dir/signed-in.json"
run state same state --storage-state "$work_dir/signed-in.json"
run between late between
run extra extra slow
run flicker flicker opens
old=polling; run polling polling save --new-storage a=1; unset old
run total same total
run broken same broken
run time same save-time --max-time 0
old=empty; run empty empty save --new-storage a=1; unset old
for pid in $pids; do wait "$pid"; done
expect_contains "a wrong answer that comes late is named" '"" -> "sold out"' "$(said late)"
expect_contains "so is a save that comes late" 'POST /orders again' "$(said twice)"
expect_contains "a page opened in a new tab is held back and compared" 'writes: "POST /orders size=1" -> "POST /orders size=2"' "$(said printing)"
expect_contains "a page that never settles is named" "still loading or changing after 10 s on the new one" "$(said loading)"
expect_contains "an icon drawn by the style sheet is named" '::after content' "$(said icon)"
expect_contains "a fault of the dark theme is not seen in light" "0 differences" "$(said light)"
expect_contains "and is seen in dark" 'dark: opened: div#1: box' "$(said dark-theme)"
expect_contains "watching nothing is not a comparison" 'nothing that "watch" names is on either one' "$(said nothing)"
expect_contains "nor is a part missing from both" "status 1" "$(said empty)"
expect_contains "a step neither can do is named" "failed on both" "$(said gone)"
expect_contains "with the steps left out after it" "not compared, after that: click #save" "$(said gone)"
expect_contains "a fault both have is found by what should be seen" "see text=sizes from x: not seen on both" "$(said see)"
expect_contains "a fault met only from the keyboard is missed by one way in" "0 differences" "$(said one-way)"
expect_contains "and found when each way in is given" 'order 800x600 way 2: step 2, type 4: div#1 > p1: text "sizes from 4" -> "none"' "$(said ways)"
expect_eq "the way that works is not blamed" 0 "$(grep -c " way 1:" "$work_dir/ways.said" || true)"
expect_contains "equal versions differ in nothing whichever way" "in 2 ways at 1 sizes, 6 steps" "$(said ways-alike)"
expect_eq "an error at each opening is named once" 1 "$(grep -c 'errors: "" -> "no sizes"' "$work_dir/crashing.said")"
expect_contains "a save is answered 422" "0 differences" "$(said held)"
expect_contains "or let through when asked" "0 differences" "$(said sent)"
expect_contains "a request that only reads is not compared as a save" "0 differences" "$(said reads)"
expect_contains "a switch in storage is set for one version" 'type 4: div#1 > p1: text' "$(said flag)"
expect_contains "an upload and an image at another address do not differ" "0 differences" "$(said drawn)"
expect_contains "a query that picks the version is kept" 'type 4: div#1 > p1: text' "$(said query)"
expect_contains "both start from the storage state given" "0 differences" "$(said state)"
expect_contains "a wrong answer that comes late belongs to its own step" 'step 1, click #save: div#1 > p1: text' "$(said between)"
expect_contains "a part on one side only is named with its text" 'only in the new one, text "Pick a size"' "$(said extra)"
expect_contains "and again when the text changes" 'only in the new one, text "Order lost"' "$(said extra)"
expect_eq "a difference that comes back is named again" 2 "$(grep -c 'disabled "false" -> "true"' "$work_dir/flicker.said")"
expect_contains "a request kept open is no difference" "0 differences" "$(said polling)"
expect_contains "any visible match counts as seen" "0 differences" "$(said total)"
expect_contains "a broken selector is not a page that is wrong" "failed on both" "$(said broken)"
expect_contains "what the time did not reach is named" "not run, the time was up" "$(said time)"

expect_contains "the report names its commit and addresses" "old $site/old/, new $site/same/" "$(cat "$work_dir/same-flows/report.txt")"
mkdir -p "$work_dir/same-wrong"
echo "D1 ok: fine" > "$work_dir/same-wrong/report.txt.answers"
echo old > "$work_dir/same-wrong/report.txt"
output=$(compare same wrong)
expect_contains "a step with a wrong name is a usage error" "status 2" "$output"
expect_eq "no old report or answer is left to pass for a new one" "no" "$([ -e "$work_dir/same-wrong/report.txt" ] || [ -e "$work_dir/same-wrong/report.txt.answers" ] && echo yes || echo no)"
expect_contains "so is a storage entry with no value" "looks like name=value" "$(compare same save --new-storage flag)"
expect_contains "and comparing a version with itself" "nothing would be compared" "$(compare old save)"
expect_contains "and random steps with no actions" 'needs a flow with "actions"' "$(compare same save --random 2)"
expect_contains "and a broken pattern" "status 2" "$(compare same save --reads "(")"
for wrong in false null '[[null]]'; do expect_contains "and ways that are $wrong" "status 2" "$(compare same "ways-$wrong")"; done
expect_contains "and a misspelled key" 'a flow has no "way"' "$(compare same misspelled)"
expect_contains "and an empty list of ways" "list of lists of steps" "$(compare same no-ways)"
expect_contains "and a missing file" "status 2" "$(compare same missing)"

exit "$failures"

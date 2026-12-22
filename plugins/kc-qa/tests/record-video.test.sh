#!/usr/bin/env bash
# Tests kc-qa:record-video: record-video.mjs refuses a bad steps file and names each problem, and records a small
# page (fixtures/record-video) into an MP4 of the right size and length whose frames show each kind of overlay.
# Boxes §RV1 to §RV8 are in the skill, and the ui checklist (§UI21, §UI23, §UI24) hands the recording to it.
# Recording needs ffmpeg, Chrome and a folder with Playwright (KC_VIDEO_PLAYWRIGHT, default the current folder);
# without them those cases are skipped, or fail when KC_VIDEO_TEST_REQUIRED=1 (CI).
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
skill_dir=$plugin_dir/skills/record-video
recorder=$skill_dir/scripts/record-video.mjs
fixture_dir=$plugin_dir/tests/fixtures/record-video
playwright_dir=${KC_VIDEO_PLAYWRIGHT:-$PWD}
work_dir=$(mktemp -d)
server_pid=""
cleanup() { [ -z "$server_pid" ] || { kill "$server_pid" && wait "$server_pid"; } 2>/dev/null || true; rm -rf "$work_dir"; }
trap cleanup EXIT
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }
expect() { local label=$1; shift; if "$@"; then ok "$label"; else fail "$label"; fi; }
has() { grep -qF -- "$2" "$1"; }
finish() { echo "$failures failed"; [ "$failures" -eq 0 ]; }

# --- the text ---
for id in §RV1 §RV2 §RV3 §RV4 §RV5 §RV6 §RV7 §RV8; do
  expect "the skill has box $id" grep -qE "^- \[ \] $id " "$skill_dir/SKILL.md"
done
ui_checklist=$plugin_dir/skills/test-the-change/references/ui.md
expect "§UI21 asks for the walkthrough on the ticket" grep -qE '^- \[ \] §UI21 .*walkthrough' "$ui_checklist"
expect "§UI23 names the skill that records" grep -qE '^- \[ \] §UI23 .*kc-qa:record-video' "$ui_checklist"
expect "§UI24 asks for a player someone saw play" grep -qE '^- \[ \] §UI24 .*play' "$ui_checklist"

# --- the steps file ---
expect "the example in the skill is a valid steps file" node "$recorder" "$skill_dir/examples/edit-order.json" --check
cat > "$work_dir/bad.json" <<'JSON'
{ "start": "/", "device": "watch", "title": { "points": ["x"] }, "colour": "red", "before": [ { "part": "x" } ],
  "steps": [ { "click": "a", "see": "b" }, { "fill": "input" }, { "hold": "2" }, { "caption": "Hi", "at": "left" }, { "click": "a", "wait": "1" }, { "run": "alert(1)" } ] }
JSON
status=0; node "$recorder" "$work_dir/bad.json" --check > "$work_dir/bad.log" 2>&1 || status=$?
expect "a bad steps file exits 2" [ "$status" -eq 2 ]
for problem in 'ready is missing' 'device is one of' 'title: needs a heading' 'unknown key colour' 'steps[1]: needs exactly one of' \
  'steps[2]: fill needs text' 'steps[3]: hold needs a number' 'steps[4]: at is top or bottom' 'steps[5]: click has no option wait' 'steps[6]: needs exactly one of' 'before is not recorded'; do
  expect "it names: $problem" has "$work_dir/bad.log" "$problem"
done
# names <problem> <steps file text>: the check prints that problem for a steps file.
names() {
  echo "$2" > "$work_dir/one.json"
  node "$recorder" "$work_dir/one.json" --check > "$work_dir/one.log" 2>&1 || true
  expect "it names: $1" has "$work_dir/one.log" "$1"
}
start='"start": "/", "ready": "h1"'
names 'the steps file is not an object' '[]'
names 'title: points is a list of texts' "{ $start, \"title\": { \"heading\": \"T\", \"points\": [1] }, \"steps\": [ { \"hold\": 1 } ] }"
names 'steps is missing or empty' "{ $start, \"title\": { \"heading\": \"T\" } }"
names 'steps is missing or empty' "{ $start, \"title\": { \"heading\": \"T\" }, \"steps\": [] }"
names 'steps[1]: not an object' "{ $start, \"title\": { \"heading\": \"T\" }, \"steps\": [ null ] }"
names 'steps[1]: not an object' "{ $start, \"title\": { \"heading\": \"T\" }, \"steps\": [ [] ] }"
names 'steps[1]: not an object' "{ $start, \"title\": { \"heading\": \"T\" }, \"steps\": [ \"click\" ] }"
names 'steps[1]: hold needs a number' "{ $start, \"title\": { \"heading\": \"T\" }, \"steps\": [ { \"hold\": 0 } ] }"
# exits_2 <label> <text it prints> <arguments>...
exits_2() {
  local label=$1 text=$2 status=0; shift 2
  node "$recorder" "$@" > "$work_dir/usage.log" 2>&1 || status=$?
  expect "$label exits 2" [ "$status" -eq 2 ]
  expect "$label is named" has "$work_dir/usage.log" "$text"
}
example=$skill_dir/examples/edit-order.json
exits_2 "an unknown argument" "unknown argument --fast" "$example" --fast
exits_2 "no --base-url" "--base-url" "$example" --out "$work_dir/x"
exits_2 "a --base-url without http" "--base-url" "$example" --base-url localhost:3000 --out "$work_dir/x"
exits_2 "a missing --storage-state file" "--storage-state: no file" "$example" --base-url http://localhost:1 --out "$work_dir/x" --storage-state "$work_dir/none.json"
mkdir "$work_dir/empty"
status=0; node "$recorder" "$skill_dir/examples/edit-order.json" --base-url http://localhost:1 --out "$work_dir/x" --playwright-from "$work_dir/empty" > "$work_dir/none.log" 2>&1 || status=$?
if command -v ffmpeg >/dev/null; then
  expect "no Playwright exits 2 and says what to pass" [ "$status$(grep -c -- 'no playwright in .*--playwright-from' "$work_dir/none.log")" = 21 ]
fi

# --- recording ---
missing=""
command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null || missing="ffmpeg"
command -v python3 >/dev/null || missing="$missing python3"
node -e "const r=require('node:module').createRequire(process.argv[1]+'/x.js');for(const n of ['playwright','@playwright/test','playwright-core']){try{r.resolve(n);process.exit(0)}catch{}}process.exit(1)" "$playwright_dir" || missing="$missing playwright"
if [ -n "$missing" ]; then
  if [ "${KC_VIDEO_TEST_REQUIRED:-}" = 1 ]; then fail "recording cases need:$missing"; else echo "SKIP recording cases, not installed:$missing"; fi
  finish; exit
fi

python3 -u -c '
import functools, http.server, sys
class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args): pass
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=sys.argv[1]))
print(server.server_address[1])
server.serve_forever()' "$fixture_dir" > "$work_dir/port" &
server_pid=$!
for _ in $(seq 50); do [ -s "$work_dir/port" ] && break; sleep 0.1; done
base_url="http://127.0.0.1:$(cat "$work_dir/port")"

# record <name> [option]...: records $work_dir/<name>.json in the background; its exit code lands in <name>.status.
record() {
  local name=$1; shift
  ( status=0
    node "$recorder" "$work_dir/$name.json" --base-url "$base_url" --out "$work_dir/$name" --playwright-from "$playwright_dir" "$@" > "$work_dir/$name.log" 2>&1 || status=$?
    echo "$status" > "$work_dir/$name.status" ) &
  recordings+=("$!")
}
recordings=()
opening='"start": "/", "ready": "role=heading[name=\"Orders\"]", "title": { "heading": "Orders" }'
cat > "$work_dir/desktop.json" <<JSON
{ $opening, "recap": { "heading": "Recap" }, "steps": [
  { "click": "role=button[name=\"Edit order 1001\"]" }, { "see": "role=dialog" },
  { "fill": "role=textbox[name=\"Note\"]", "text": "Late" }, { "select": "role=combobox", "value": "Sent" },
  { "caption": "Over the dialog", "at": "top" }, { "click": "role=button[name=\"Save\"]" }, { "see": "text=Sent (Late)" },
  { "part": "The rest" }, { "scrollTo": "#footer" }, { "highlight": "#status", "label": "New" } ] }
JSON
cat > "$work_dir/phone.json" <<JSON
{ $opening, "device": "phone", "steps": [ { "caption": "One two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen" }, { "highlight": "role=heading", "label": "Title", "at": "bottom" } ] }
JSON
cat > "$work_dir/twice.json" <<JSON
{ $opening, "steps": [ { "click": "role=button" } ] }
JSON
# An earlier recording in the folder, which a failed one must not leave behind.
mkdir -p "$work_dir/twice/moments"; touch "$work_dir/twice/twice.mp4" "$work_dir/twice/review.png" "$work_dir/twice/moments/01-title.png"
cat > "$work_dir/tablet.json" <<JSON
{ $opening, "device": "tablet",
  "before": [ { "click": "#edit" }, { "select": "role=combobox", "value": "Sent" }, { "click": "#save" }, { "caption": "Unseen" } ],
  "steps": [ { "see": "text=Sent ()" }, { "see": "text=Welcome back" },
    { "highlight": "#status" }, { "press": "Tab" }, { "caption": "Pressed" },
    { "highlight": "#status" }, { "open": "/#again" }, { "hold": 0.5 }, { "caption": "Opened" },
    { "scrollTo": "#footer" }, { "highlight": "#middle" },
    { "highlight": "role=heading" }, { "highlight": "#footer" } ] }
JSON
echo "{ \"cookies\": [], \"origins\": [ { \"origin\": \"$base_url\", \"localStorage\": [ { \"name\": \"greeting\", \"value\": \"Welcome back\" } ] } ] }" > "$work_dir/state.json"
cat > "$work_dir/native.json" <<JSON
{ $opening, "steps": [ { "click": "#remove" } ] }
JSON
# A Playwright whose browsers both fail to start, each for its own reason.
mkdir -p "$work_dir/broken/node_modules/playwright-core"
echo 'exports.chromium = { launch: async ({ channel }) => { throw new Error(channel ? "chrome crashed" : "not downloaded") } }' > "$work_dir/broken/node_modules/playwright-core/index.js"
cp "$work_dir/native.json" "$work_dir/nobrowser.json"
for name in desktop phone twice native; do record "$name"; done
record tablet --storage-state "$work_dir/state.json"
record nobrowser --playwright-from "$work_dir/broken"
wait "${recordings[@]}"

probe() { ffprobe -v error -select_streams v:0 -show_entries "$1" -of csv=p=0 "$2" 2>/dev/null || true; }
# read_pixel <image> <x> <y>: the colour there, as "r g b".
read_pixel() { ffmpeg -v error -i "$1" -vf "format=rgb24,crop=1:1:$2:$3" -frames:v 1 -f rawvideo - | od -An -tu1 | xargs; }
# is_near <r g b> <r g b>: within 12 of each other, since a video never keeps a colour exactly.
is_near() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, " "); split(b, y, " "); for (i = 1; i <= 3; i++) { d = x[i] - y[i]; if (x[i] == "" || d > 12 || d < -12) exit 1 } }'; }
readonly INK="31 41 51"

for name in desktop phone tablet; do
  expect "$name: exits 0" [ "$(cat "$work_dir/$name.status")" = 0 ]
  [ "$(cat "$work_dir/$name.status")" = 0 ] || cat "$work_dir/$name.log"
done
video=$work_dir/desktop/desktop.mp4
expect "desktop: twice the pixels of a 1440x810 page" [ "$(probe stream=width,height "$video")" = "2880,1620" ]
expect "phone: twice the pixels of a 390x844 page" [ "$(probe stream=width,height "$work_dir/phone/phone.mp4")" = "780,1688" ]
expect "desktop: plays everywhere (H.264, yuv420p)" [ "$(probe stream=codec_name,pix_fmt "$video")" = "h264,yuv420p" ]
said=$(sed -n 's/^video: .*(\([0-9.]*\) s,.*/\1/p' "$work_dir/desktop.log")
real=$(probe format=duration "$video")
# Five texts of at least 2 s each, plus about 6 s of clicks and scrolling.
expect "desktop: every text got its reading time (${real:-none} s)" awk -v d="${real:-0}" 'BEGIN { exit !(d > 14 && d < 40) }'
expect "desktop: the length it prints is the file's" awk -v a="${said:-0}" -v b="${real:-9}" 'BEGIN { d = a - b; exit !(d < 0.2 && d > -0.2) }'
expect "desktop: prints when each part starts" grep -qE '^parts: 0:[0-9]{2} The rest \| 0:[0-9]{2} Recap$' "$work_dir/desktop.log"
expect "desktop: one image per card, caption and highlight" [ "$(cd "$work_dir/desktop/moments" && echo *)" = "01-title.png 02-caption.png 03-part.png 04-highlight.png 05-recap.png" ]
expect "desktop: a sheet of the whole video" [ -s "$work_dir/desktop/review.png" ]
ffmpeg -v error -i "$video" -frames:v 1 "$work_dir/first.png"
expect "the first frame is the title card" is_near "$(read_pixel "$work_dir/first.png" 1440 40)" "$INK"
expect "the last text is the recap card" is_near "$(read_pixel "$work_dir/desktop/moments/05-recap.png" 1440 40)" "$INK"
# At the caption's height, left of its text: its own colour, not the dimmed page behind an open dialog.
expect "a caption shows above an open dialog" is_near "$(read_pixel "$work_dir/desktop/moments/02-caption.png" 1440 74)" "$INK"
expect "a highlight dims the page around it" is_near "$(read_pixel "$work_dir/desktop/moments/04-highlight.png" 40 1580)" "192 195 198"
# The heading's box ends about 82 CSS px down the phone page; the label's colour left of its text, at 102, shows it is below.
expect "a label asked for below the box sits below it" is_near "$(read_pixel "$work_dir/phone/moments/03-highlight.png" 45 204)" "214 69 69"
phone_seconds=$(probe format=duration "$work_dir/phone/phone.mp4")
# Fifteen words take 5.7 s; held for the shortest time, the whole video would be about 7 s.
expect "a longer caption stays up longer (${phone_seconds:-none} s)" awk -v d="${phone_seconds:-0}" 'BEGIN { exit !(d > 10) }'
tablet=$work_dir/tablet
expect "tablet: twice the pixels of a 1180x820 page" [ "$(probe stream=width,height "$tablet/tablet.mp4")" = "2360,1640" ]
expect "steps in before run and are not recorded" [ "$(cd "$tablet/moments" && echo *)" = "01-title.png 02-highlight.png 03-caption.png 04-highlight.png 05-caption.png 06-highlight.png 07-highlight.png 08-highlight.png" ]
readonly PAPER="255 255 255"
expect "a highlight dims the tablet page" is_near "$(read_pixel "$tablet/moments/02-highlight.png" 40 1580)" "192 195 198"
expect "a key press takes the highlight away" is_near "$(read_pixel "$tablet/moments/03-caption.png" 40 1580)" "$PAPER"
expect "opening an address takes the highlight away" is_near "$(read_pixel "$tablet/moments/05-caption.png" 40 1580)" "$PAPER"
# The last highlight is up for the video's last 2.8 s; just before that the page scrolls to it.
tablet_seconds=$(probe format=duration "$tablet/tablet.mp4")
ffmpeg -v error -ss "$(awk -v d="${tablet_seconds:-4}" 'BEGIN { print d - 3.2 }')" -i "$tablet/tablet.mp4" -frames:v 1 "$work_dir/scroll.png"
expect "a highlight is gone before the page scrolls to the next" is_near "$(read_pixel "$work_dir/scroll.png" 40 1580)" "$PAPER"
# Nothing but the dimmed page in the top 115 CSS px, where a fixed header would be.
brightest=$(ffmpeg -v error -i "$tablet/moments/06-highlight.png" -vf "crop=2360:230:0:0,format=gray,signalstats,metadata=print:key=lavfi.signalstats.YMAX:file=-" -f null - | sed -n 's/.*YMAX=//p')
expect "scrolling up stops clear of a page header (${brightest:-none})" [ "${brightest:-255}" -lt 215 ]
expect "an app error is printed after a recording" has "$work_dir/desktop.log" "app error: Fixture noise"
expect "an app error is printed after a failure" has "$work_dir/twice.log" "app error: Fixture noise"
expect "the browser's own confirm box stops it" [ "$(cat "$work_dir/native.status")" = 1 ]
expect "the confirm box is named" has "$work_dir/native.log" 'confirm "Remove both orders?"'
expect "with no browser, both reasons are given" [ "$(grep -c 'chrome crashed\|not downloaded' "$work_dir/nobrowser.log")" = 2 ]
expect "a selector that matches two elements stops it" [ "$(cat "$work_dir/twice.status")" = 1 ]
expect "the failure names the step" grep -qF 'failed at steps[1] click "role=button"' "$work_dir/twice.log"
expect "the failure leaves a picture" [ -s "$work_dir/twice/failure.png" ]
expect "the failure leaves nothing of an earlier recording" [ "$(cd "$work_dir/twice" && echo *)" = "failure.png" ]

finish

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
for id in 1 2 3 4 5 6 7 8; do
  expect "the skill has box §RV$id" grep -qE "^- \[ \] §RV$id " "$skill_dir/SKILL.md"
done
ui_checklist=$plugin_dir/skills/test-the-change/references/ui.md
expect "§UI21 asks for the walkthrough on the ticket" grep -qE '^- \[ \] §UI21 .*walkthrough' "$ui_checklist"
expect "§UI23 names the skill that records" grep -qE '^- \[ \] §UI23 .*kc-qa:record-video' "$ui_checklist"
expect "the hand-off names the skill that records" grep -qF 'record a walkthrough video (`kc-qa:record-video`)' "$plugin_dir/../kc-process/skills/ready-for-human-review/SKILL.md"
expect "§UI24 asks for a player someone saw play" grep -qE '^- \[ \] §UI24 .*play' "$ui_checklist"

# --- the steps file ---
expect "the example in the skill is a valid steps file" node "$recorder" "$skill_dir/examples/edit-order.json" --check
cat > "$work_dir/bad.json" <<'JSON'
{ "start": "/", "device": "watch", "title": { "points": ["x"] }, "colour": "red",
  "steps": [ { "click": "a", "see": "b" }, { "fill": "input" }, { "hold": "2" }, { "caption": "Hi", "at": "left" }, { "click": "a", "wait": "1" }, { "run": "alert(1)" } ] }
JSON
status=0; node "$recorder" "$work_dir/bad.json" --check > "$work_dir/bad.log" 2>&1 || status=$?
expect "a bad steps file exits 2" [ "$status" -eq 2 ]
for problem in 'ready is missing' 'device is one of' 'title: needs a heading' 'unknown key colour' 'steps[1]: needs exactly one of' \
  'steps[2]: fill needs text' 'steps[3]: hold needs a number' 'steps[4]: at is top or bottom' 'steps[5]: click has no option wait' 'steps[6]: needs exactly one of'; do
  expect "it names: $problem" has "$work_dir/bad.log" "$problem"
done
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

# record <name>: records $work_dir/<name>.json in the background; its exit code lands in <name>.status.
record() {
  ( status=0
    node "$recorder" "$work_dir/$1.json" --base-url "$base_url" --out "$work_dir/$1" --playwright-from "$playwright_dir" > "$work_dir/$1.log" 2>&1 || status=$?
    echo "$status" > "$work_dir/$1.status" ) &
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
{ $opening, "device": "phone", "steps": [ { "caption": "Narrow" }, { "highlight": "role=heading", "label": "Title", "at": "bottom" } ] }
JSON
cat > "$work_dir/twice.json" <<JSON
{ $opening, "steps": [ { "click": "role=button" } ] }
JSON
for name in desktop phone twice; do record "$name"; done
wait "${recordings[@]}"

probe() { ffprobe -v error -select_streams v:0 -show_entries "$1" -of csv=p=0 "$2" 2>/dev/null || true; }
# pixel <image> <x> <y>: the colour there, as "r g b".
pixel() { ffmpeg -v error -i "$1" -vf "format=rgb24,crop=1:1:$2:$3" -frames:v 1 -f rawvideo - | od -An -tu1 | xargs; }
# is_near <r g b> <r g b>: within 12 of each other, since a video never keeps a colour exactly.
is_near() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, " "); split(b, y, " "); for (i = 1; i <= 3; i++) { d = x[i] - y[i]; if (x[i] == "" || d > 12 || d < -12) exit 1 } }'; }
readonly INK="31 41 51"

for name in desktop phone; do
  expect "$name: exits 0" [ "$(cat "$work_dir/$name.status")" = 0 ]
  [ "$(cat "$work_dir/$name.status")" = 0 ] || cat "$work_dir/$name.log"
done
video=$work_dir/desktop/desktop.mp4
expect "desktop: twice the pixels of a 1440x810 page" [ "$(probe stream=width,height "$video")" = "2880,1620" ]
expect "phone: twice the pixels of a 390x844 page" [ "$(probe stream=width,height "$work_dir/phone/phone.mp4")" = "780,1688" ]
expect "desktop: plays everywhere (H.264, yuv420p)" [ "$(probe stream=codec_name,pix_fmt "$video")" = "h264,yuv420p" ]
said=$(sed -n 's/^video: .*(\([0-9.]*\) s,.*/\1/p' "$work_dir/desktop.log")
real=$(probe format=duration "$video")
# Five texts of at least 2 s each, plus the clicks between them.
expect "desktop: every text got its reading time (${real:-none} s)" awk -v d="${real:-0}" 'BEGIN { exit !(d > 10 && d < 40) }'
expect "desktop: the length it prints is the file's" awk -v a="${said:-0}" -v b="${real:-9}" 'BEGIN { d = a - b; exit !(d < 0.2 && d > -0.2) }'
expect "desktop: prints when each part starts" grep -qE '^parts: 0:[0-9]{2} The rest \| 0:[0-9]{2} Recap$' "$work_dir/desktop.log"
expect "desktop: one image per card, caption and highlight" [ "$(cd "$work_dir/desktop/moments" && echo *)" = "01-title.png 02-caption.png 03-part.png 04-highlight.png 05-recap.png" ]
expect "desktop: a sheet of the whole video" [ -s "$work_dir/desktop/review.png" ]
ffmpeg -v error -i "$video" -frames:v 1 "$work_dir/first.png"
expect "the first frame is the title card" is_near "$(pixel "$work_dir/first.png" 1440 40)" "$INK"
expect "the last text is the recap card" is_near "$(pixel "$work_dir/desktop/moments/05-recap.png" 1440 40)" "$INK"
# At the caption's height, left of its text: its own colour, not the dimmed page behind an open dialog.
expect "a caption shows above an open dialog" is_near "$(pixel "$work_dir/desktop/moments/02-caption.png" 1440 74)" "$INK"
expect "a highlight dims the page around it" is_near "$(pixel "$work_dir/desktop/moments/04-highlight.png" 40 1580)" "192 195 198"
# The heading's box ends about 82 CSS px down the phone page; the label's colour left of its text, at 102, shows it is below.
expect "a label asked for below the box sits below it" is_near "$(pixel "$work_dir/phone/moments/03-highlight.png" 45 204)" "214 69 69"
expect "a selector that matches two elements stops it" [ "$(cat "$work_dir/twice.status")" = 1 ]
expect "the failure names the step" grep -qF 'failed at steps[1] click "role=button"' "$work_dir/twice.log"
expect "the failure leaves a picture" [ -s "$work_dir/twice/failure.png" ]
expect "the failure leaves no video" [ ! -e "$work_dir/twice/twice.mp4" ]

finish

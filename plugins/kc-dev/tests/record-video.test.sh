#!/usr/bin/env bash
# Tests kc-dev:record-change-walkthrough: record-video.mjs refuses a bad steps file and names each problem, and records a small
# page (fixtures/record-video) into an MP4 of the right size and length whose frames show each kind of overlay.
# Recording needs ffmpeg, Chrome and a folder with Playwright (KC_VIDEO_PLAYWRIGHT, default the current folder);
# without them those cases are skipped, or fail when KC_VIDEO_TEST_REQUIRED=1.
set -euo pipefail
# The voice every machine can be expected to have, so a run does not depend on what else is installed.
export RECORD_VIDEO_VOICE=say

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
skill_dir=$plugin_dir/skills/record-change-walkthrough
fixture_dir=$plugin_dir/tests/fixtures/record-video
playwright_dir=${KC_VIDEO_PLAYWRIGHT:-$PWD}
work_dir=$(mktemp -d)
server_pid=""
cleanup() { [ -z "$server_pid" ] || { kill "$server_pid" && wait "$server_pid"; } 2>/dev/null || true; rm -rf "$work_dir"; }
trap cleanup EXIT
# Most cases read plain colours, so they record with a copy of the script that has no theme beside it.
mkdir -p "$work_dir/plain/scripts"; cp "$skill_dir"/scripts/* "$work_dir/plain/scripts/"
recorder=$work_dir/plain/scripts/record-video.mjs
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }
expect() { local label=$1; shift; if "$@"; then ok "$label"; else fail "$label"; fi; }
has() { grep -qF -- "$2" "$1"; }
finish() { echo "$failures failed"; [ "$failures" -eq 0 ]; }

# A machine with no voice (CI on Linux) gets a stand-in for say: a tone, about as long as the words would take.
if ! command -v say >/dev/null; then
  mkdir "$work_dir/voice"
  cat > "$work_dir/voice/say" <<'SH'
#!/bin/sh
[ "$1" = -o ] || exit 0
words=$(wc -w)
ffmpeg -v error -f lavfi -i sine=frequency=220:sample_rate=22050 -t "$(awk -v n="$words" 'BEGIN { print n / 3 }')" "$2"
SH
  chmod +x "$work_dir/voice/say"
  PATH=$work_dir/voice:$PATH
fi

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
# A narrated video has to tell the viewer what to do. A part's card is gone by the time its actions happen.
cat > "$work_dir/mute.json" <<'JSON'
{ "start": "/", "ready": "h1", "title": { "heading": "T" }, "recap": { "heading": "R" }, "steps": [
  { "part": "A guest opens the link", "say": "A guest opens the link." }, { "click": "a" }, { "highlight": "b" },
  { "caption": "c", "say": "Press Edit, then Save." }, { "click": "d" }, { "see": "e" }, { "click": "f" } ] }
JSON
status=0; node "$recorder" "$work_dir/mute.json" --check > "$work_dir/mute.log" 2>&1 || status=$?
expect "a video that does not say what to do exits 2" [ "$status" -eq 2 ]
named=$(sed -n 's/^  \([a-z]*\(\[[0-9]*\]\)*\).*/\1/p' "$work_dir/mute.log" | xargs)
expect "it names each step left unsaid ($named)" [ "$named" = "title recap steps[2] steps[3]" ]
# said <say> <steps>: the check's exit code for actions under one sentence.
said() {
  echo "{ \"start\": \"/\", \"ready\": \"h1\", \"title\": { \"heading\": \"T\", \"say\": \"T.\" }, \"steps\": [ { \"see\": \"h1\", \"say\": \"$1\" }, $2 ] }" > "$work_dir/said.json"
  node "$recorder" "$work_dir/said.json" --check > "$work_dir/said.log" 2>&1
}
save='{ "click": "role=button[name=\"Save order\"]" }'
expect "a sentence that names the control passes" said 'Now press Save.' "$save"
expect "one sentence may name several controls" said 'Open Actions, choose Preview, then press Escape.' \
  '{ "click": "role=button[name=\"Actions\"]" }, { "click": "role=menuitem[name=\"Preview\"]" }, { "press": "Escape" }'
expect "a control found by test id needs no name" said 'Now accept.' '{ "click": "[data-testid=\"ok\"]" }'
expect "a value picked can be what is named" said 'Choose Sent.' '{ "select": "role=combobox[name=\"Status\"]", "value": "Sent" }'
for unsaid in 'Click.' 'Your credit is saved.'; do
  if said "$unsaid" '{ "click": "role=button[name=\"Edit\"]" }'; then fail "\"$unsaid\" does not name Edit"; else ok "\"$unsaid\" does not name Edit"; fi
done
expect "--silent needs no narration" node "$recorder" "$work_dir/mute.json" --check --silent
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
if command -v ffmpeg >/dev/null; then
  exits_2 "an unknown voice" "--voice starts with" "$example" --base-url http://localhost:1 --out "$work_dir/x" --voice shout
  RECORD_VIDEO_TTS=$work_dir/none exits_2 "a voice that is not installed" "not installed" "$example" --base-url http://localhost:1 --out "$work_dir/x" --voice kokoro
fi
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
cat > "$work_dir/script.json" <<JSON
{ "start": "/", "ready": "h1", "title": { "heading": "Orders", "say": "Orders." }, "steps": [ { "hold": 6 }, { "see": "#status", "say": "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty" } ] }
JSON
cat > "$work_dir/parts.json" <<JSON
{ $opening, "steps": [ { "part": "First" }, { "hold": 0.5 } ] }
JSON
cat > "$work_dir/native.json" <<JSON
{ $opening, "steps": [ { "click": "#remove" } ] }
JSON
cat > "$work_dir/late.json" <<JSON
{ "start": "/#late", "ready": "role=heading[name=\"Orders\"]", "title": { "heading": "Orders" }, "recap": { "heading": "Recap" }, "steps": [ { "see": "#status" } ] }
JSON
# A title far too long to sit and watch: the card still leaves in time.
cat > "$work_dir/wordy.json" <<JSON
{ "start": "/", "ready": "h1", "title": { "heading": "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty twentyone twentytwo twentythree twentyfour" }, "steps": [ { "hold": 0.5 } ] }
JSON
# A Playwright whose browsers both fail to start, each for its own reason.
mkdir -p "$work_dir/broken/node_modules/playwright-core"
echo 'exports.chromium = { launch: async ({ channel }) => { throw new Error(channel ? "chrome crashed" : "not downloaded") } }' > "$work_dir/broken/node_modules/playwright-core/index.js"
cp "$work_dir/native.json" "$work_dir/nobrowser.json"
for name in desktop phone twice native late; do record "$name" --silent; done
# Silent, so the voice does not keep the card up: the cap is what is tested.
record wordy --silent
record parts --silent
record tablet --silent --storage-state "$work_dir/state.json"
record nobrowser --silent --playwright-from "$work_dir/broken"
mkdir -p "$work_dir/themed-kit/scripts" "$work_dir/themed-kit/theme"; cp "$skill_dir"/scripts/* "$work_dir/themed-kit/scripts/"
echo '{ "card": "#103996", "logo": "logo.svg" }' > "$work_dir/themed-kit/theme/theme.json"
echo '<svg xmlns="http://www.w3.org/2000/svg" width="100" height="40"><rect width="100" height="40" fill="white"/></svg>' > "$work_dir/themed-kit/theme/logo.svg"
recorder=$work_dir/themed-kit/scripts/record-video.mjs
cat > "$work_dir/themed.json" <<JSON
{ "start": "/", "ready": "h1", "title": { "heading": "Orders", "say": "Orders." }, "steps": [ { "caption": "Spoken aloud" } ] }
JSON
record themed
record script
wait "${recordings[@]}"

probe() { ffprobe -v error -select_streams v:0 -show_entries "$1" -of csv=p=0 "$2" 2>/dev/null || true; }
# read_pixel <image> <x> <y>: the colour there, as "r g b".
read_pixel() { ffmpeg -v error -i "$1" -vf "format=rgb24,crop=1:1:$2:$3" -frames:v 1 -f rawvideo - | od -An -tu1 | xargs; }
# is_near <r g b> <r g b>: within 12 of each other, since a video never keeps a colour exactly.
is_near() { awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, " "); split(b, y, " "); for (i = 1; i <= 3; i++) { d = x[i] - y[i]; if (x[i] == "" || d > 12 || d < -12) exit 1 } }'; }
readonly INK="31 41 51"

for name in desktop phone tablet wordy; do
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
expect "desktop: every text got its reading time (${real:-none} s)" awk -v d="${real:-0}" 'BEGIN { exit !(d > 14 && d < 60) }'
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
# Fifteen words take 4.75 s; held for the shortest time, the whole video would be about 9 s.
expect "a longer caption stays up longer (${phone_seconds:-none} s)" awk -v d="${phone_seconds:-0}" 'BEGIN { exit !(d > 10.5) }'
tablet=$work_dir/tablet
expect "tablet: twice the pixels of a 1180x820 page" [ "$(probe stream=width,height "$tablet/tablet.mp4")" = "2360,1640" ]
expect "steps in before run and are not recorded" [ "$(cd "$tablet/moments" && echo *)" = "01-title.png 02-highlight.png 03-caption.png 04-highlight.png 05-caption.png 06-highlight.png 07-highlight.png 08-highlight.png" ]
readonly PAPER="255 255 255"
expect "a highlight dims the tablet page" is_near "$(read_pixel "$tablet/moments/02-highlight.png" 40 1580)" "192 195 198"
expect "a key press takes the highlight away" is_near "$(read_pixel "$tablet/moments/03-caption.png" 40 1580)" "$PAPER"
expect "opening an address takes the highlight away" is_near "$(read_pixel "$tablet/moments/05-caption.png" 40 1580)" "$PAPER"
# Nothing but the dimmed page in the top 115 CSS px, where a fixed header would be.
brightest=$(ffmpeg -v error -i "$tablet/moments/06-highlight.png" -vf "crop=2360:230:0:0,format=gray,signalstats,metadata=print:key=lavfi.signalstats.YMAX:file=-" -f null - | sed -n 's/.*YMAX=//p')
expect "scrolling up stops clear of a page header (${brightest:-none})" [ "${brightest:-255}" -lt 215 ]
# levels <video> <x> <y>: how bright that pixel is in each frame, one number a line.
levels() { ffmpeg -v error -i "$1" -vf "format=gray,crop=1:1:$2:$3" -f rawvideo - | od -An -v -tu1 | tr -s ' ' '\n' | sed '/^$/d'; }
# between <low> <high>: how many of those numbers are inside, ends left out.
between() { awk -v low="$1" -v high="$2" '$1 > low && $1 < high { n++ } END { print n + 0 }'; }
levels "$work_dir/wordy/wordy.mp4" 1440 40 > "$work_dir/wordy.levels"
# The frame where the page is fully there, at 30 a second: 4 s of card and its fade.
card_frames=$(awk '$1 > 235 { print NR; exit }' "$work_dir/wordy.levels")
expect "a wordy card leaves within 5 s (${card_frames:-never} frames)" [ "${card_frames:-999}" -le 150 ]
# Both fades together: a slow machine captures few frames of each, and a cut leaves none.
dissolve=$(between 60 235 < "$work_dir/wordy.levels")
expect "cards fade, not cut ($dissolve frames between)" [ "$dissolve" -ge 2 ]
last=$(tail -n 1 "$work_dir/wordy.levels")
expect "a video with no recap ends faded out (brightness ${last:-none})" [ "${last:-255}" -lt 60 ]
# The plain frames just before the last highlight: the scroll and the wait after it, so a highlight that stayed up
# until the next one was drawn would leave none. Real time, so a slow machine only makes it longer.
gap=$(levels "$tablet/tablet.mp4" 40 1580 | awk '$1 > 250 { plain++ } $1 < 200 { if (plain) last = plain; plain = 0 } END { print last + 0 }')
expect "a highlight is gone before the page scrolls to the next ($gap plain frames)" [ "$gap" -ge 6 ]
# Dimmed is about 195 and plain 255, so anything between is a highlight on its way in or out.
dimming=$(levels "$tablet/tablet.mp4" 40 1580 | between 205 245)
expect "a highlight fades in and out ($dimming frames between)" [ "$dimming" -ge 8 ]
expect "themed: exits 0" [ "$(cat "$work_dir/themed.status")" = 0 ]
themed=$work_dir/themed/themed.mp4
ffmpeg -v error -i "$themed" -frames:v 1 "$work_dir/themed.png"
read -r red _ blue <<< "$(read_pixel "$work_dir/themed.png" 2700 1500)"
expect "the theme colours the cards (red ${red:-none}, blue ${blue:-none})" [ "$(( ${blue:-0} - ${red:-0} ))" -gt 100 ]
expect "the theme's logo is on the title card" is_near "$(read_pixel "$work_dir/themed.png" 300 150)" "255 255 255"
audio() { ffprobe -v error -select_streams a -show_entries stream=codec_name -of csv=p=0 "$1"; }
expect "a long silence fails the recording" [ "$(cat "$work_dir/script.status")" = 1 ]
expect "it says where" grep -qE 'silent: 0:[0-9]{2} to 0:[0-9]{2}' "$work_dir/script.log"
expect "a video spoken throughout passes" [ "$(cat "$work_dir/themed.status")" = 0 ]
# A narrated video keeps the screen's shape. 1418 is in the subtitle's lower padding, 12% above the bottom: grey
# over the white page only while a subtitle is up.
expect "a narrated video is no taller than the page" [ "$(probe stream=width,height "$work_dir/script/script.mp4")" = "2880,1620" ]
levels "$work_dir/script/script.mp4" 1440 1418 > "$work_dir/subtitle.levels"
subtitled=$(awk '$1 > 60 && $1 < 110 && NR > 150 { n++ } END { print n + 0 }' "$work_dir/subtitle.levels")
expect "what is said shows as a subtitle ($subtitled frames)" [ "$subtitled" -gt 90 ]
# box_width <frame number>: how wide the subtitle is in that frame.
box_width() { ffmpeg -v error -i "$work_dir/script/script.mp4" -vf "select=eq(n\\,$1),format=gray,crop=2880:1:0:1418" -frames:v 1 -f rawvideo - | od -An -v -tu1 | tr -s ' ' '\n' | between 60 110; }
# The first unbroken run of subtitled frames: the video's fade out is grey too.
read -r first last <<< "$(awk 'NR > 150 && $1 > 60 && $1 < 110 { if (!a) a = NR; b = NR; next } a { exit } END { print a + 10, b - 12 }' "$work_dir/subtitle.levels")"
widths="$(box_width "${first:-0}") $(box_width "${last:-0}")"
expect "the subtitle moves on with the voice (widths $widths)" awk -v w="$widths" 'BEGIN { split(w, x, " "); d = x[1] - x[2]; exit !(x[1] > 200 && x[2] > 200 && (d > 20 || d < -20)) }'
expect "--silent has no sound" [ -z "$(audio "$work_dir/wordy/wordy.mp4")" ]
if command -v say >/dev/null; then
  expect "it is narrated" [ "$(audio "$themed")" = aac ]
  # The loudest moment of the track, in dB: silence reads as -91.
  loudest=$(ffmpeg -i "$themed" -vn -af volumedetect -f null - 2>&1 | sed -n 's/.*max_volume: \(-*[0-9]*\).*/\1/p')
  expect "the voice can be heard (${loudest:-none} dB)" [ "${loudest:--91}" -gt -40 ]
fi
# The page is white at this pixel: any bright frame before the part card leaves is the app showing through.
flash=$(levels "$work_dir/parts/parts.mp4" 1440 40 | awk '$1 > 70 { print NR; exit }')
expect "one card follows another with no app between (first bright frame ${flash:-none})" [ "${flash:-0}" -gt 120 ]
if command -v say >/dev/null; then
  # Twenty spoken words over a half-second step: the video waits for the voice.
  spoken=$(probe format=duration "$work_dir/script/script.mp4")
  expect "a step's own narration is said in full (${spoken:-none} s)" awk -v d="${spoken:-0}" 'BEGIN { exit !(d > 11) }'
fi
expect "an app error is printed after a recording" has "$work_dir/desktop.log" "app error: Fixture noise"
expect "an app error is printed after a failure" has "$work_dir/twice.log" "app error: Fixture noise"
expect "the browser's own confirm box stops it" [ "$(cat "$work_dir/native.status")" = 1 ]
expect "the confirm box is named" has "$work_dir/native.log" 'confirm "Remove both orders?"'
expect "one that opens after the last step stops it too" has "$work_dir/late.log" 'confirm "Still there?"'
expect "and it leaves no video" [ ! -e "$work_dir/late/late.mp4" ]
expect "with no browser, both reasons are given" [ "$(grep -c 'chrome crashed\|not downloaded' "$work_dir/nobrowser.log")" = 2 ]
expect "a selector that matches two elements stops it" [ "$(cat "$work_dir/twice.status")" = 1 ]
expect "the failure names the step" grep -qF 'failed at steps[1] click "role=button"' "$work_dir/twice.log"
expect "the failure leaves a picture" [ -s "$work_dir/twice/failure.png" ]
expect "the failure leaves nothing of an earlier recording" [ "$(cd "$work_dir/twice" && echo *)" = "failure.png" ]

finish

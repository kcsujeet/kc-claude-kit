#!/usr/bin/env bash
# Tests skills/finish/scripts/watch-pr.sh with a fake `gh`: each look at the pull request answers from the next
# numbered file, and the listener prints a prepared stream.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
watch=$(dirname "$tests_dir")/skills/finish/scripts/watch-pr.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

mkdir "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$LOOKS_DIR/calls"
if [ "$1" = event ]; then
  cat "$LOOKS_DIR/stream"
  [ ! -f "$LOOKS_DIR/stay" ] || { echo "$$" > "$LOOKS_DIR/pid"; exec sleep 30; }
  exit 0
fi
case "$*" in *"--json state --jq"*) cat "$LOOKS_DIR/state" 2> /dev/null; exit 0 ;; esac
look=$(grep '^pr view' "$LOOKS_DIR/calls" | grep -vc -e '--json state --jq')
while [ "$look" -gt 1 ] && [ ! -f "$LOOKS_DIR/$look" ]; do look=$((look - 1)); done
cat "$LOOKS_DIR/$look"
STUB
chmod +x "$work_dir/bin/gh"

address=https://github.com/a/shop/pull/12
connected="Listening for events."
# watch_stream <stream> <option or ""> <look>...: sets `output` and `status`. STAY=1 keeps the listener connected.
watch_stream() {
  export LOOKS_DIR=$work_dir/looks
  rm -rf "$LOOKS_DIR"
  mkdir "$LOOKS_DIR"
  printf '%s\n' "$1" > "$LOOKS_DIR/stream"
  [ -z "${STAY:-}" ] || touch "$LOOKS_DIR/stay"
  printf '%s' "${STATE:-OPEN}" > "$LOOKS_DIR/state"
  local option=$2 number=0 look
  shift 2
  for look in "$@"; do number=$((number + 1)); printf '%s' "$look" > "$LOOKS_DIR/$number"; done
  status=0
  output=$(PATH="$work_dir/bin:$PATH" bash "$watch" "$address" "$option" 2>&1) || status=$?
}

watch_stream "$connected"$'\n'"Reconnecting"$'\n'"$connected" "" open open approved
expect_eq "an approval given while the connection was down ends the wait" 0 "$status"
expect_eq "and is shown" "changed while not connected: approved" "$output"

watch_stream "$connected"$'\n'"Reconnecting"$'\n'"$connected" "" open
expect_eq "a reconnect with nothing new is not an event" 2 "$status"
expect_contains "a listener that stops says it is not watching" "not watching: the listener stopped" "$output"

STAY=1 watch_stream "$connected"$'\n''{"type":"review"}' "" open
expect_eq "an event ends the wait" 0 "$status"
expect_eq "and is shown as sent" 'event: {"type":"review"}' "$output"
listener=$(cat "$LOOKS_DIR/pid" 2> /dev/null || true)
sleep 0.2
expect_eq "no listener is left running" gone "$(kill -0 "${listener:-999999}" 2> /dev/null && echo running || echo gone)"

expect_eq "your own pushes are not listened for" 0 "$(grep -c -e head.changed -e ,headRefOid "$LOOKS_DIR/calls" || true)"
watch_stream "$connected" --commits open
expect_eq "--commits listens for and compares new commits" 3 "$(grep -c -e head.changed -e ,headRefOid "$LOOKS_DIR/calls")"

next="check the change in production"
STATE=MERGED watch_stream "$connected"$'\n''{"type":"state"}' "" open
expect_contains "a merge is followed by the check in production" "$next" "$output"
STATE=MERGED watch_stream "$connected"$'\n'"Reconnecting"$'\n'"$connected" "" open open merged
expect_contains "so is one made while the connection was down" "$next" "$output"
STATE=CLOSED watch_stream "$connected"$'\n''{"type":"state"}' "" open
expect_eq "a pull request closed without a merge says nothing of production" 'event: {"type":"state"}' "$output"

watch_stream "$connected" "" ""
expect_eq "a pull request that cannot be read exits 2" 2 "$status"
expect_contains "and says it is not watching" "not watching: could not read" "$output"
status=0; bash "$watch" 12 > /dev/null 2>&1 || status=$?
expect_eq "a number without its address is a usage error" 2 "$status"

exit "$((failures > 0))"

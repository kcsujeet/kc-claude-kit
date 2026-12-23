#!/usr/bin/env bash
# Tests skills/finish/scripts/watch-checks.sh with a fake `gh` that answers each look from the next numbered file.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
watch=$(dirname "$tests_dir")/skills/finish/scripts/watch-checks.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

mkdir "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$LOOKS_DIR/calls"
look=$(wc -l < "$LOOKS_DIR/calls" | tr -d ' ')
while [ "$look" -gt 1 ] && [ ! -f "$LOOKS_DIR/$look" ]; do look=$((look - 1)); done
if grep -q "^error: " "$LOOKS_DIR/$look"; then sed "s/^error: //" "$LOOKS_DIR/$look" >&2; exit 1; fi
cat "$LOOKS_DIR/$look"
# The real one exits 8 while a check runs and 1 when one failed.
grep -q pending "$LOOKS_DIR/$look" && exit 8
grep -q '"fail"' "$LOOKS_DIR/$look" && exit 1
exit 0
STUB
chmod +x "$work_dir/bin/gh"

# watch_looks <look>...: runs the script while gh answers with these looks in turn; sets `output`, `status`, `calls`.
watch_looks() {
  export LOOKS_DIR=$work_dir/looks
  rm -rf "$work_dir/looks"
  mkdir "$work_dir/looks"
  local number=0 look
  for look in "$@"; do number=$((number + 1)); printf '%s' "$look" > "$LOOKS_DIR/$number"; done
  status=0
  output=$(PATH="$work_dir/bin:$PATH" KC_CHECKS_WAIT=0 KC_CHECKS_LOOKS=8 KC_CHECKS_START_LOOKS=4 bash "$watch" 12 --repo shop/storefront 2>&1) || status=$?
  calls=$(wc -l < "$LOOKS_DIR/calls" | tr -d ' ')
}
check() { printf '{"bucket":"%s","name":"%s","startedAt":"%s","completedAt":"%s"}' "$@"; }

start=2026-01-02T10:00:00Z
passed=$(check pass Tests "$start" 2026-01-02T10:00:55Z)
failed=$(check fail Lint "$start" 2026-01-02T10:01:05Z)
running=$(check pending Types "$start" 0001-01-01T00:00:00Z)
cancelled=$(check cancel Build "$start" 2026-01-02T10:00:09Z)
skipped=$(check skipping Deploy 0001-01-01T00:00:00Z 0001-01-01T00:00:00Z)

watch_looks "[$passed,$running]" "[$passed]"
expect_eq "it waits while a check runs, then passes" 0 "$status"
expect_eq "it prints the result, the time and the name" "$(printf 'pass\t55s\tTests')" "$output"
expect_eq "it looks once more after the last one ends" 3 "$calls"
expect_contains "it asks for the pull request of the given repo" "pr checks 12 --repo shop/storefront" "$(head -1 "$LOOKS_DIR/calls")"

watch_looks "[$passed,$failed]"
expect_eq "a failed check exits 1" 1 "$status"
expect_contains "a failed check is named with its time" "$(printf 'fail\t65s\tLint')" "$output"

watch_looks "[$passed,$skipped]"
expect_eq "a skipped check is not a failure" 0 "$status"
expect_contains "a check that never ran has no time" "$(printf 'skipping\t-\tDeploy')" "$output"

none_yet="error: no checks reported on the 'main' branch"
watch_looks "$none_yet" "[$passed]" "[$passed,$running]" "[$passed,$failed]"
expect_eq "a check that starts late is still waited for" 1 "$status"
watch_looks "[$passed]" "[$passed,$running]" "[$passed]" "[$passed,$failed]"
expect_eq "one quiet look between two running ones is not the end" 1 "$status"

watch_looks "[$passed,$cancelled]"
expect_eq "a cancelled check exits 1" 1 "$status"

watch_looks "$none_yet"
expect_eq "no check at all exits 2" 2 "$status"
expect_contains "no check at all says so" "no check started on 12" "$output"
expect_eq "no check at all does not use up every look" 4 "$calls"

refused="error: HTTP 401: Bad credentials"
watch_looks "$refused"
expect_eq "a refusal by GitHub exits 2" 2 "$status"
expect_contains "a refusal shows what GitHub said" "HTTP 401: Bad credentials" "$output"
expect_eq "a refusal is tried three times" 3 "$calls"
watch_looks "$refused" "$refused" "[$passed]"
expect_eq "a short network problem is waited out" 0 "$status"

watch_looks "[$passed,$running]"
expect_eq "giving up while one still runs exits 2" 2 "$status"
expect_contains "giving up says so" "gave up waiting" "$output"
expect_contains "a check that still runs has no time" "$(printf 'pending\t-\tTypes')" "$output"

status=0; bash "$watch" > /dev/null 2>&1 || status=$?
expect_eq "no pull request is a usage error" 2 "$status"
status=0; output=$(bash "$watch" 12 --watch 2>&1) || status=$?
expect_contains "an unknown option is a usage error" "usage: watch-checks.sh" "$output"

exit "$failures"

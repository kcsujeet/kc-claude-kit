#!/usr/bin/env bash
# Tests skills/test/scripts/plant-bugs.mjs: a break no test notices is listed, a noticed one is not, and the code is
# always put back.
# shellcheck disable=SC2016 # the dollar signs belong to the code under test
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plant=$(dirname "$tests_dir")/skills/test/scripts/plant-bugs.mjs
work_dir=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$work_dir"' EXIT
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

cd "$work_dir"
git init -q -b main .
git config user.name t
git config user.email t@example.test
echo 'export const name = "shop"' > price.mjs
git add -A && git commit -qm base
git checkout -qb change
cat > price.mjs <<'CODE'
export const name = "shop"
export const isFree = (cents) => cents === 0
export const label = (count) => (count > 1 ? 'a === b' : 'one')
export const text =
  label('x')
// a comment with true === false
CODE
cat > price.test.mjs <<'CODE'
import { isFree, label } from './price.mjs'
if (!isFree(0) || isFree(5)) process.exit(1)
label(2)
CODE
git add -A && git commit -qm change
original=$(cat price.mjs)
run_plant() { status=0; output=$(node "$plant" --base main "$@" 2>&1) || status=$?; }

run_plant --run 'node price.test.mjs'
expect_eq "the breaks nobody checks are listed, and the checked ones are not" "missed price.mjs:3: export const label = (count) => (count > 1 ? 'a === b' : 'one') => export const label = (count) => (count <= 1 ? 'a === b' : 'one')
missed price.mjs:3: export const label = (count) => (count > 1 ? 'a === b' : 'one') => export const label = (count) => (count > 2 ? 'a === b' : 'one')
4 of 4 breaks tried, 2 noticed, 2 missed" "$(sort -r <<< "$output" | sed -n '1,2p' | sort; tail -1 <<< "$output")"
expect_eq "a missed break fails" 1 "$status"
expect_eq "the code is put back" "$original" "$(cat price.mjs)"

echo "import { label as other } from './price.mjs'; if (other(1) !== 'one' || other(2) === 'one') process.exit(1)" >> price.test.mjs
run_plant --run 'node price.test.mjs'
expect_eq "with the check added, none is missed" "0 4 of 4 breaks tried, 4 noticed, 0 missed" "$status $output"

run_plant --run 'node price.test.mjs' --only other
expect_contains "--only leaves the rest alone" "no line this can break" "$output"
run_plant --run 'false'
expect_contains "tests that fail from the start are said" "2 plant-bugs.mjs: the tests fail before anything is broken" "$status $output"
run_plant
expect_eq "no command is a usage error" 2 "$status"

# Slow tests: one break is always tried, and the summary says how many were not.
run_plant --run 'sleep 0.4; node price.test.mjs' --seconds 0.1
expect_contains "a short run says what it left out" "1 of 4 breaks tried" "$output"

# Stopped in the middle, by a signal and by a machine that goes away.
node "$plant" --base main --run 'sleep 1; node price.test.mjs' > /dev/null 2>&1 &
planter=$!
for _ in $(seq 100); do [ ! -e .git/plant-bugs.json ] || break; sleep 0.05; done
kill -TERM "$planter"
wait "$planter" 2> /dev/null || true
expect_eq "a stopped run puts the code back" "$original" "$(cat price.mjs)"
node "$plant" --base main --run 'sleep 1; node price.test.mjs' > /dev/null 2>&1 &
planter=$!
for _ in $(seq 100); do [ ! -e .git/plant-bugs.json ] || break; sleep 0.05; done
sleep 0.1
kill -KILL "$planter"
wait "$planter" 2> /dev/null || true
expect_eq "(the code is still broken after a kill)" no "$([ "$original" = "$(cat price.mjs)" ] && echo yes || echo no)"
run_plant --run 'node price.test.mjs'
expect_eq "the next run puts it back first" "0 $original" "$status $(cat price.mjs)"

# Ruby lines without brackets, and each item of a list. The stand-in tests read the file, so no Ruby is needed.
git checkout -qf main && git checkout -qb ruby
cat > refund_job.rb <<'CODE'
class RefundJob < ApplicationJob
  SKIPPED = [TooOld, TooLarge].freeze
  discard_on NotFound
  retry_on Timeout,
    wait: 5.seconds
  def perform(order)
    return unless order
    notify order, :refunded
  end
end
CODE
cat > hook.mjs <<'CODE'
const [open, setOpen] = useState()
}, [open, setOpen])
CODE
git add -A && git commit -qm ruby
run_plant --run 'grep -q "TooOld" refund_job.rb && grep -q "notify" refund_job.rb' --only refund_job.rb
expect_eq "a declaration and a list item nobody checks are listed, and the checked ones are not" "missed refund_job.rb:2: SKIPPED = [TooOld, TooLarge].freeze => SKIPPED = [TooOld].freeze
missed refund_job.rb:3: discard_on NotFound => (removed)
4 of 4 breaks tried, 2 noticed, 2 missed" "$(sort -r <<< "$output" | sed -n '1,2p' | sort; tail -1 <<< "$output")"
run_plant --run 'true' --only hook.mjs
expect_contains "unpacked values and a hook's list are left alone" "no line this can break" "$output"

exit "$failures"

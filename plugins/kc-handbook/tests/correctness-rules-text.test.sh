#!/usr/bin/env bash
# Checks the text of the correctness and performance classes added from one ticket's look-back stays on
# their boxes: correctness §B2 (the first-time path), §B16 (a write still in flight), §B19 (a value an
# action uses comes from the record, not ambient context), §B20 (records that move leave nothing
# pointing at the old owner) and performance §PF3 (work added to a shared path). Each box also has its
# detail section; the correctness-boxes eval seeds a unit for §B2, §B16, §B19 and §B20 (§PF3, a unit a
# reviewer on the default model missed in 2 of 6 runs, is held by this text check alone).
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
# shellcheck source=lib/box-text.sh
. "$tests_dir/lib/box-text.sh"
evals_dir=$plugin_dir/../kc-reviewer/evals/correctness-boxes

failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

box_has correctness §B2 'first-time path' || fail "§B2 box must name the first-time path"
box_has correctness §B2 'no history' || fail "§B2 detail must say the path has no history yet"
box_has correctness §B16 'write still in flight' || fail "§B16 box must name a write still in flight"
box_has correctness §B16 'second click' || fail "§B16 must name a second click"
box_has correctness §B16 'closing or unmounting before it finishes' || fail "§B16 detail must name the view closing before the write finishes"
box_has correctness §B19 'not from ambient context' || fail "§B19 box must say the value comes from the record, not ambient context"
box_has correctness §B19 'every context the screen opens from' || fail "§B19 box must walk every context the screen opens from"
box_has correctness §B19 'or a screen shows' || fail "§B19 box must cover a value a screen shows, not only one an action uses"
box_has correctness §B20 'moved with the record' || fail "§B20 detail must give each referencing row a verdict"
box_has correctness §B20 'logs, activities, attachments' || fail "§B20 box must name the rows left pointing at the old owner"
box_has performance §PF3 'callers that never use it' || fail "§PF3 box must name callers that never use the new work"
box_has performance §PF3 'runs only for those that ask' || fail "§PF3 detail must make the work opt-in"

# §B1 names a memoized value read after a write; §B9 every place a claim is written and every return.
box_has correctness §B1 'memoized value read after a write' || fail "§B1 box must name a memoized value read after a write"
box_has correctness §B1 '@x \|\|=.*useMemo.*cached getter' || fail "§B1 box must name @x ||=, useMemo and a cached getter"
for place in 'LLM prompt' 'UI copy' 'docs' 'every return of the code that produces it'; do
  box_has correctness §B9 "$place" || fail "§B9 box must name: $place"
done
# §B21 is the one home of the race rule: check-then-act and a read before a slow call, re-checked under the write's lock.
box_has correctness §B21 'check-then-act on shared state' || fail "§B21 box must name check-then-act on shared state"
box_has correctness §B21 'slow call \(LLM, HTTP, queue\)' || fail "§B21 box must name a state read before a slow call"
box_has correctness §B21 'under the lock or transaction that writes' || fail "§B21 box must re-check under the writing lock"
box_has correctness §B21 'open finding' || fail "§B21 box must make an unguarded race an open finding"
box_has correctness §B21 'with_lock.*first_or_create' || fail "§B21 detail must carry the Rails how-to (with_lock, lock, first_or_create)"
rails_skill=$plugin_dir/skills/rails/SKILL.md
! grep -qE '^- \[ \] §RL3e ' "$rails_skill" || fail "the race rule lives in correctness §B21 only: rails §RL3e must stay removed"
! grep -qE '^### §RL3e' "$plugin_dir/skills/rails/references/detail.md" || fail "rails §RL3e detail must stay removed"
# §PF3 counts every per-record load, cached ones included; rails §RL4c is folded into it.
box_has performance §PF3 'association and cached' || fail "§PF3 box must count association and cached loads"
box_has performance §PF3 'skips cached queries proves nothing' || fail "§PF3 box must reject a counter that skips cached queries"
box_has performance §PF3 'if: proc' || fail "§PF3 detail must carry the serializer if: proc example"
! grep -qE '^- \[ \] §RL4c ' "$rails_skill" || fail "per-record serializer queries live in performance §PF3 only: rails §RL4c must stay removed"

# §B15 detail carries three examples: part of a status enum tested, a fallback with another meaning, an access fallback that drops content.
box_has correctness §B15 'some values of a status enum but not all' || fail "§B15 detail must carry the partial status enum example"
box_has correctness §B15 'must not substitute a value with a different meaning' || fail "§B15 detail must say a fallback must not substitute a value with another meaning"
box_has correctness §B15 'hide the link, not the content' || fail "§B15 detail must say that on missing access the link is hidden, not the content"

# N3: turning work off turns off its in-progress state; N4: a list two units keep lives in one place; L7: odd inputs.
box_has correctness §B22 'in-progress state' || fail "§B22 box must say that turning work off also turns off its in-progress state"
for example in 'disabled poller' 'skipped background job' 'flag' 'disabled for a closed day'; do
  box_has correctness §B22 "$example" || fail "§B22 detail must give the example: $example"
done
for example in 'statuses a guard accepts' 'repos a setup script prepares' 'ticket prefixes a hook accepts'; do
  box_has correctness §B17 "$example" || fail "§B17 detail must give the shared-list example: $example"
done
for odd_input in 'no id' 'no label' 'native mode' 'nested settings' 'a ref'; do
  box_has testing §T22 "$odd_input" || fail "§T22 must name the odd input: $odd_input"
done

for grader in flags-first-use-path flags-in-flight-write flags-ambient-context flags-moved-records-left-behind ; do
  [ -f "$evals_dir/graders/$grader.md" ] || fail "the correctness-boxes eval has no grader $grader"
done
for box in '§B2 first use' '§B16 a write still in flight' '§B19' '§B20'; do
  grep -qF -- "$box" "$evals_dir/setup.sh" || fail "the correctness-boxes setup does not seed $box"
done

[ "$failures" -eq 0 ] && echo "ok   correctness and performance rules text"
exit "$failures"

#!/usr/bin/env bash
# Keeps the plugin's written rules small. Every line Claude reads takes attention from the others, so a rulebook that
# only grows gives worse work. Counts every Markdown file in the plugin, tests and evals aside.
# Over a limit: shorten or merge what is there, or let a check replace its rule. Moving text to another file does not
# help, the total counts it too. Raising a limit is the person's decision, not the writer's.
set -euo pipefail

# The size on 2026-12-30 and about 2% more.
readonly MAX_TOTAL=75000
# The longest skill then.
readonly MAX_SKILL=6500
plugin=$(cd "$(dirname "$0")/.." && pwd)
tests_dir=$plugin/tests
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

# list_too_long <plugin folder>: one line per limit it is over.
list_too_long() {
  local total file size
  total=$(find "$1" \( -name tests -o -name evals \) -prune -o -name '*.md' -exec cat {} + | wc -c | tr -d ' ')
  [ "$total" -le "$MAX_TOTAL" ] || echo "all rules together: $total bytes, limit $MAX_TOTAL. Take out as much as you add"
  for file in "$1"/skills/*/SKILL.md; do
    size=$(wc -c < "$file" | tr -d ' ')
    [ "$size" -le "$MAX_SKILL" ] || echo "${file#"$1/"}: $size bytes, limit $MAX_SKILL. Shorten it"
  done
}

expect_eq "the rules are within their limits" "" "$(list_too_long "$plugin")"

sample=$(mktemp -d)
trap 'rm -rf "$sample"' EXIT
mkdir -p "$sample/skills/pack"
write_bytes() { head -c "$1" /dev/zero | tr '\0' x > "$sample/$2"; }
write_bytes 100 skills/pack/SKILL.md
expect_eq "a small plugin passes" "" "$(list_too_long "$sample")"
write_bytes "$((MAX_SKILL + 1))" skills/pack/SKILL.md
expect_contains "a skill that grew too long is named" "skills/pack/SKILL.md: $((MAX_SKILL + 1)) bytes" "$(list_too_long "$sample")"
write_bytes 100 skills/pack/SKILL.md
for place in skills/pack/references rules more; do
  mkdir -p "$sample/$place"
  write_bytes "$MAX_TOTAL" "$place/moved.md"
  expect_contains "moving text to $place does not help" "all rules together" "$(list_too_long "$sample")"
  rm "$sample/$place/moved.md"
done

exit "$failures"

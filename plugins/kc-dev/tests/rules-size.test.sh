#!/usr/bin/env bash
# Keeps the plugin's written rules small. Every line Claude reads takes attention from the others, so a rulebook that
# only grows gives worse work. Counts the Markdown Claude reads: skills, their references, rules and agents.
# Over a limit: shorten or merge what is there, or let a check replace its rule. Moving text to another file does not
# help, the total counts it too. Raising a limit is the person's decision, not the writer's.
set -euo pipefail

readonly MAX_TOTAL=75000
readonly MAX_SKILL=6500
plugin=$(cd "$(dirname "$0")/.." && pwd)
tests_dir=$plugin/tests
# shellcheck source=lib/assertions.sh
. "$tests_dir/lib/assertions.sh"

# list_too_long <plugin folder>: one line per limit it is over.
list_too_long() {
  local total file size
  # feature-map.md is written by a script and read by search.
  total=$(find "$1/skills" "$1/rules" "$1/agents" -name '*.md' ! -name feature-map.md -exec cat {} + | wc -c | tr -d ' ')
  [ "$total" -le "$MAX_TOTAL" ] || echo "all rules together: $total bytes, limit $MAX_TOTAL. Take out as much as you add"
  for file in "$1"/skills/*/SKILL.md; do
    size=$(wc -c < "$file" | tr -d ' ')
    [ "$size" -le "$MAX_SKILL" ] || echo "${file#"$1/"}: $size bytes, limit $MAX_SKILL. Shorten it"
  done
}

expect_eq "the rules are within their limits" "" "$(list_too_long "$plugin")"

sample=$(mktemp -d)
trap 'rm -rf "$sample"' EXIT
mkdir -p "$sample/skills/pack/references" "$sample/rules" "$sample/agents"
write_bytes() { head -c "$1" /dev/zero | tr '\0' x > "$sample/$2"; }
write_bytes 100 skills/pack/SKILL.md
expect_eq "a small plugin passes" "" "$(list_too_long "$sample")"
write_bytes "$((MAX_SKILL + 1))" skills/pack/SKILL.md
expect_contains "a skill that grew too long is named" "skills/pack/SKILL.md: $((MAX_SKILL + 1)) bytes" "$(list_too_long "$sample")"
write_bytes 100 skills/pack/SKILL.md
write_bytes "$MAX_TOTAL" skills/pack/references/more.md
expect_contains "moving text to a reference does not help" "all rules together" "$(list_too_long "$sample")"

exit "$failures"

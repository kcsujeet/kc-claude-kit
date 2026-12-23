#!/usr/bin/env bash
# Every skill, reviewer and file the plugin's own text names exists, so no step points at nothing.
set -euo pipefail
cd "$(dirname "$0")/.."
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

names=$(grep -rhoE 'kc-dev:[a-z-]+' skills agents | sort -u)
for name in $names; do
  short=${name#kc-dev:}
  [ -f "skills/$short/SKILL.md" ] || [ -f "agents/$short.md" ] || fail "$name is no skill or reviewer"
done
# shellcheck disable=SC2016 # the variable's name is what is searched for
files=$(grep -rhoE '\$\{CLAUDE_PLUGIN_ROOT\}/[A-Za-z0-9_./-]+' skills agents | sort -u)
while IFS= read -r file; do
  [ -f "${file#*\}/}" ] || fail "$file does not exist"
done <<< "$files"
# A path in backticks inside a skill's own text is one beside it.
# shellcheck disable=SC2016 # the backticks are what is searched for
for skill in skills/*/SKILL.md; do
  while IFS= read -r file; do
    [ -z "$file" ] || [ -f "$(dirname "$skill")/$file" ] || fail "$skill names $file, which does not exist"
  done <<< "$(grep -oE '`(references|examples|scripts)/[A-Za-z0-9_./-]+`' "$skill" | tr -d '`' | sort -u)"
done
others=$(grep -rnE 'kc-(handbook|engineer|process|reviewer|qa|instructions|autopilot)' skills agents rules hooks scripts || true)
[ -z "$others" ] || fail "the plugin names an old one: $others"

echo "$(wc -w <<< "$names" | tr -d ' ') names checked, $failures failed"
[ "$failures" -eq 0 ]

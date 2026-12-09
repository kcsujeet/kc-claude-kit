#!/usr/bin/env bash
# Checks every plugin agent file against kc-process:delegate: the kit uses no weaker model, so each agent
# names its model as `inherit` (the parent session's, which runs the strongest) or a strongest one, and
# the review agents (kc-reviewer's reviewer and skeptic) also say `effort: medium`.
# Usage: agent-model-tiers.test.sh [<plugins dir>] (default: this repo's plugins/).
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugins_root=${1:-$(dirname "$(dirname "$tests_dir")")}

review_agents=" kc-reviewer/reviewer kc-reviewer/skeptic "
allowed_models='^(inherit|best|opus|fable|claude-opus-.*|claude-fable-.*)$'

failures=0
checked=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
front_matter_value() {
  awk -v key="$1" 'NR==1 && /^---$/ { fm=1; next } fm && /^---$/ { exit } fm && index($0, key ":") == 1 { sub(/^[a-z]+:[[:space:]]*/, ""); print; exit }' "$2"
}

for agent_file in "$plugins_root"/*/agents/*.md; do
  [ -f "$agent_file" ] || continue
  checked=$((checked + 1))
  plugin=$(basename "$(dirname "$(dirname "$agent_file")")")
  agent="$plugin/$(basename "$agent_file" .md)"
  model=$(front_matter_value model "$agent_file")
  if [ -z "$model" ]; then
    fail "$agent has no model: line, so it inherits whatever spawns it unnamed"
  elif ! grep -Eq "$allowed_models" <<< "$model"; then
    fail "$agent runs on $model; the kit uses no weaker model, say inherit or a strongest one"
  fi
  if [[ "$review_agents" == *" $agent "* ]]; then
    [ "$model" = inherit ] || fail "$agent is a review agent and must say model: inherit, not ${model:-nothing}"
    effort=$(front_matter_value effort "$agent_file")
    [ "$effort" = medium ] || fail "$agent is a review agent and must say effort: medium, not ${effort:-nothing}"
  fi
done

[ "$checked" -gt 0 ] || fail "no agent files under $plugins_root"
[ "$failures" -eq 0 ] && echo "ok   $checked agent files on the strongest model"
exit "$failures"

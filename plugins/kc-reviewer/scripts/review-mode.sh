#!/usr/bin/env bash
# Prints how kc-reviewer:code-review runs its gates: "parallel" (one agent per gate, the default) or
# "sequential" (the session grades each gate itself, one after another, and dispatches no agent).
# The one reader of the setting; no other script or skill parses it.
#
# Usage: review-mode.sh [--mode parallel|sequential] [<settings.json>...]
#   Precedence, strongest first: --mode (this run only), the KC_REVIEW_MODE environment variable
#   (Claude Code puts a settings.json "env" entry there, a project's over the user's), then the "env"
#   entry of the settings files read here, a later file over an earlier one, then parallel.
#   Default files: ~/.claude/settings.json, .claude/settings.json, .claude/settings.local.json
#   (missing ones are skipped).
#
# Exits 0 printing the mode; 2 on a value that is neither mode (the message names where it came
# from), a file that is not valid JSON, or a missing jq.
set -euo pipefail

script_name=$(basename "$0")
mode_values='parallel|sequential'

mode=""
if [ "${1:-}" = --mode ]; then
  [ "$#" -ge 2 ] || { echo "usage: $script_name [--mode parallel|sequential] [<settings.json>...]" >&2; exit 2; }
  mode=$2
  shift 2
  printf '%s' "$mode" | grep -Eqx "$mode_values" || { echo "$script_name: --mode is parallel or sequential, not \"$mode\"" >&2; exit 2; }
  echo "$mode"
  exit 0
fi

if [ "$#" -gt 0 ]; then
  files=("$@")
else
  files=("$HOME/.claude/settings.json" ".claude/settings.json" ".claude/settings.local.json")
fi

source_name=default
mode=parallel
if [ -n "${KC_REVIEW_MODE:-}" ]; then
  mode=$KC_REVIEW_MODE
  source_name="the KC_REVIEW_MODE environment variable"
else
  command -v jq >/dev/null 2>&1 || { echo "$script_name: jq is required; install it (for example: brew install jq)" >&2; exit 2; }
  for file in "${files[@]}"; do
    [ -f "$file" ] || continue
    jq empty "$file" 2>/dev/null || { echo "$script_name: $file is not valid JSON, so its settings were not read. Fix the file." >&2; exit 2; }
    from_file=$(jq -r '.env.KC_REVIEW_MODE // empty' "$file")
    if [ -n "$from_file" ]; then
      mode=$from_file
      source_name=$file
    fi
  done
fi

printf '%s' "$mode" | grep -Eqx "$mode_values" || { echo "$script_name: KC_REVIEW_MODE in $source_name is parallel or sequential, not \"$mode\"" >&2; exit 2; }
echo "$mode"

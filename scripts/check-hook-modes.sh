#!/usr/bin/env bash
# Fails when a hook command in any plugin's hooks/hooks.json runs a script directly
# (not through `bash <file>`) and that script is not executable in git. Claude Code
# then gets "permission denied", reports that the hook "gave no usable answer" and
# skips the check, on every matching tool call.
# Usage: check-hook-modes.sh [<repo root>]
set -euo pipefail

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
cd "$root"
bad=0
# The literal text hooks.json uses for the plugin's own folder.
# shellcheck disable=SC2016
plugin_root_ref='${CLAUDE_PLUGIN_ROOT}'
for hooks in plugins/*/hooks/hooks.json; do
  [ -f "$hooks" ] || continue
  plugin=${hooks%/hooks/hooks.json}
  while IFS= read -r file; do
    path="$plugin/${file#"$plugin_root_ref"/}"
    mode=$(git ls-files -s -- "$path" | awk '{print $1}')
    if [ -z "$mode" ]; then
      echo "$hooks: $path is not tracked by git"
      bad=1
    elif [ "$mode" != 100755 ]; then
      echo "$hooks: $path is mode $mode; run: git update-index --chmod=+x $path"
      bad=1
    fi
  done < <(jq -r '.. | .command? // empty' "$hooks" | awk '$1 != "bash" && $1 != "sh"' | grep -o "[$]{CLAUDE_PLUGIN_ROOT}/[^\" ]*" | sort -u)
done
exit "$bad"

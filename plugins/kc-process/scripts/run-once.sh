#!/usr/bin/env bash
# Runs a slow check (a full test suite, a type check) once per content: when the same command already passed on the
# same files, it says so and exits 0 without running it again (kc-process:self-correct, "A later push").
#
# Usage: run-once.sh [--passed] <command> [<arg>...]
#
#   --passed  Run nothing: exit 0 when the command already passed on this content, 1 when it did not.
#
# The content is the working tree's hash (kc-reviewer's tree-hash.sh: edits, deletions and untracked files that are not
# ignored), so any edit means a new run. Only a pass is recorded, under <git dir>/kc-run-once/, with the folder it ran
# in. A failing command is never recorded and its exit code is passed on. Files that changed while the command ran
# record nothing: the pass belongs to neither content. Outside a checkout, or with kc-reviewer missing, it just runs.
# Exit 2 on a usage error.
set -uo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
is_passed_check_only=false
if [ "${1:-}" = --passed ]; then is_passed_check_only=true; shift; fi
[ "$#" -ge 1 ] || { echo "usage: $(basename "$0") [--passed] <command> [<arg>...]" >&2; exit 2; }

get_tree() { bash "$(kit_plugin_root kc-reviewer 2>/dev/null)/scripts/tree-hash.sh" 2>/dev/null; }
tree=$(get_tree)
git_dir=$(git rev-parse --absolute-git-dir 2>/dev/null)
if [ -z "$tree" ] || [ -z "$git_dir" ]; then
  ! $is_passed_check_only || exit 1
  "$@"
  exit $?
fi

record_key=$({ printf '%s\0' "$tree" "$(git rev-parse --show-prefix)" "$@"; } | git hash-object --stdin)
record=$git_dir/kc-run-once/$record_key
if $is_passed_check_only; then [ -f "$record" ]; exit; fi
if [ -f "$record" ]; then
  echo "run-once: already passed on this content at $(cat "$record"), not run again: $*"
  exit 0
fi
"$@"
status=$?
if [ "$status" -eq 0 ] && [ "$(get_tree)" = "$tree" ]; then
  mkdir -p "$git_dir/kc-run-once"
  date -u +%Y-%m-%dT%H:%M:%SZ > "$record"
fi
exit "$status"

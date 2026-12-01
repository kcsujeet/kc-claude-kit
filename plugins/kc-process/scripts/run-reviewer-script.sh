#!/usr/bin/env bash
# Runs one of kc-reviewer's scripts by name, so a kc-process skill can call it with its own
# ${CLAUDE_PLUGIN_ROOT}: the reviewer sits beside this plugin in a checkout and under its own version
# folder in the install cache, and scripts/lib/kit-path.sh finds it in either.
#
# Usage: run-reviewer-script.sh <script-name.sh> [<args>...]
#   Runs kc-reviewer's scripts/<script-name.sh> with the args, from the caller's directory, and exits
#   with its status. Exits 2 on a usage error, a name with a slash, a script that is not there, or when
#   kc-reviewer is not installed.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -ge 1 ] || { echo "usage: $script_name <script-name.sh> [<args>...]" >&2; exit 2; }
target_name=$1
shift
case "$target_name" in
  */* | "" | .*) echo "$script_name: give the script's name only, not a path: $target_name" >&2; exit 2 ;;
esac

# shellcheck source=lib/kit-path.sh
. "${0%/*}/lib/kit-path.sh"
reviewer_root=$(kit_plugin_root kc-reviewer) || { echo "$script_name: kc-reviewer is not installed beside kc-process" >&2; exit 2; }
target=$reviewer_root/scripts/$target_name
[ -f "$target" ] || { echo "$script_name: kc-reviewer has no scripts/$target_name" >&2; exit 2; }
exec bash "$target" "$@"

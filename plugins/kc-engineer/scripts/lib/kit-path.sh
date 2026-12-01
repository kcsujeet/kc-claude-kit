# shellcheck shell=bash
# Finds a plugin this one depends on, so a script can run another plugin's files. Sourced, never executed.
# Each plugin carries its own copy: it has to find its dependencies before it can load anything from them.
#
# kit_plugin_root <plugin>: prints the plugin's folder, next to this one in a checkout (plugins/<name>)
# or under the highest version of its own folder in the install cache (cache/<marketplace>/<name>/<version>);
# prints nothing and returns 1 when it is not installed.
kit_plugin_root() {
  local own found
  own=$(cd "${BASH_SOURCE[0]%/*}/../.." && pwd)
  if [ -d "$own/../$1" ]; then
    (cd "$own/../$1" && pwd)
    return 0
  fi
  found=$(find "$own/../../$1" -mindepth 1 -maxdepth 1 -type d 2>/dev/null | sort -V | tail -n 1 || true)
  [ -n "$found" ] || return 1
  (cd "$found" && pwd)
}

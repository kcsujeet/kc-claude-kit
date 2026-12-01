#!/usr/bin/env bash
# Tests scripts/check-loaded-version.sh against a throwaway Claude config whose
# installed_plugins.json the tests rewrite, and checks that only kc-process runs it, for the whole kit.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/check-loaded-version.sh"
repo_root=$(cd "$tests_dir/../../.." && pwd)
if ! command -v jq >/dev/null 2>&1; then
  echo "FAIL jq is required to run these tests"
  exit 1
fi

config="$work_dir/config"
data="$work_dir/data"
cache="$config/plugins/cache/shop-kit/kc-process"
mkdir -p "$config/plugins"

# Writes installed_plugins.json with kc-process installed at each given version (one entry per
# version, as installs at different scopes are), and one unrelated plugin.
write_installed_plugins() {
  local entries="[]" version
  for version in "$@"; do
    entries=$(jq -c --arg v "$version" --arg path "$cache/$version" \
      '. + [{scope: "user", installPath: $path, version: $v}]' <<< "$entries")
  done
  jq -n --argjson topics "$entries" --arg other "$config/plugins/cache/elsewhere/other/1.0.0" '{version: 2, plugins: {
    "kc-process@shop-kit": $topics,
    "other@elsewhere": [{scope: "user", installPath: $other, version: "1.0.0"}]}}' \
    > "$config/plugins/installed_plugins.json"
}

# Runs the hook for session <id>, with the plugin loaded from <root>. Extra VAR=value arguments
# override the environment.
run_check() {
  local session=$1 root=$2
  shift 2
  printf '{"session_id":"%s"}' "$session" \
    | env CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_DATA="$data" CLAUDE_PLUGIN_ROOT="$root" "$@" \
      bash "$script"
}

behind_line() {
  echo "This session runs kc-process $1, but $2 is installed: its newer rules aren't active here until the person types /reload-plugins or starts a new session. Ask them for it now, in the host's question box with an answer to click where it has one, and do no other work until they have reloaded: all of it depends on the newer rules."
}

write_installed_plugins 3.1.0
expect_eq "the loaded version is the installed one: says nothing" "" "$(run_check s1 "$cache/3.1.0")"

write_installed_plugins 3.1.1
expect_eq "a newer version installed: says which, and asks for /reload-plugins" \
  "$(behind_line 3.1.0 3.1.1)" "$(run_check s1 "$cache/3.1.0")"
expect_eq "says it once per session, not on every message" "" "$(run_check s1 "$cache/3.1.0")"
expect_eq "a session started after /clear or /branch hears it too" \
  "$(behind_line 3.1.0 3.1.1)" "$(run_check s2 "$cache/3.1.0")"

write_installed_plugins 3.1.2
expect_eq "a newer version again: says it again" "$(behind_line 3.1.0 3.1.2)" "$(run_check s1 "$cache/3.1.0")"
expect_eq "after /reload-plugins (the hook's path is the installed one): says nothing" "" \
  "$(run_check s1 "$cache/3.1.2")"

write_installed_plugins 3.1.2 3.1.0
expect_eq "installed at two scopes, one of them the loaded version: says nothing" "" \
  "$(run_check s3 "$cache/3.1.0")"

expect_eq "a copy loaded from a clone, which nothing installed: says nothing, in a session told before too" "" \
  "$(run_check s1 "$work_dir/clone/plugins/kc-process")"
expect_eq "no session id in the payload: says nothing" "" \
  "$(printf '{}' | CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_DATA="$data" CLAUDE_PLUGIN_ROOT="$cache/3.0.0" bash "$script")"
expect_eq "no plugin data directory: says nothing" "" "$(run_check s5 "$cache/3.0.0" CLAUDE_PLUGIN_DATA=)"

# --print-stale prints the installed versions when the loaded copy is not installed, and nothing otherwise.
print_stale() { CLAUDE_CONFIG_DIR="$config" CLAUDE_PLUGIN_ROOT="$1" bash "$script" --print-stale < /dev/null; }
write_installed_plugins 3.1.2
expect_eq "--print-stale: an older loaded copy prints the installed version" "3.1.2" "$(print_stale "$cache/3.1.0")"
expect_eq "--print-stale: the installed copy prints nothing" "" "$(print_stale "$cache/3.1.2")"
expect_eq "--print-stale: a copy loaded from a clone prints nothing" "" "$(print_stale "$work_dir/clone/plugins/kc-process")"
write_installed_plugins 3.1.2 3.1.0
expect_eq "--print-stale: installed at two scopes, one the loaded copy, prints nothing" "" "$(print_stale "$cache/3.1.0")"

# One check for the kit: kc-process registers it, and no other plugin carries a copy or registers one.
for plugin_dir in "$repo_root"/plugins/*/; do
  plugin=$(basename "$plugin_dir")
  registered=$(jq -r '[.hooks.UserPromptSubmit[]?.hooks[].command] | any(contains("scripts/check-loaded-version.sh"))' \
    "$plugin_dir/hooks/hooks.json" 2>/dev/null || echo false)
  if [ "$plugin" = kc-process ]; then
    expect_eq "$plugin registers the check on each message" true "$registered"
  else
    expect_eq "$plugin does not register its own copy of the check" false "$registered"
    expect_eq "$plugin carries no copy of the script" false \
      "$([ -e "$plugin_dir/scripts/check-loaded-version.sh" ] && echo true || echo false)"
  fi
done

finish

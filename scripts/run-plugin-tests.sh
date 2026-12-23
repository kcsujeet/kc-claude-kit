#!/usr/bin/env bash
# Runs every plugin's test runners in parallel, the largest starting first. Every top-level *.sh in
# plugins/<plugin>/tests/ is a runner; helpers and fixtures live in subfolders. Run from the repo root.
#
# Usage: run-plugin-tests.sh
#   Each runner's output is printed whole in its own ::group:: block once all have finished, headed by
#   its outcome, seconds taken and path. Exits 0 when every runner passed, 1 when any failed (their
#   outcome lines are printed last), 2 on a usage error or when there is no runner.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -eq 0 ] || { echo "usage: $script_name" >&2; exit 2; }
runners=()
while IFS= read -r runner; do runners+=("$runner"); done < <(ls -S plugins/*/tests/*.sh 2>/dev/null)
[ "${#runners[@]}" -gt 0 ] || { echo "$script_name: no plugin has a test runner" >&2; exit 2; }

log_dir=$(mktemp -d)
trap 'rm -rf "$log_dir"' EXIT
get_log_file_name() { printf '%s.log' "$(printf %s "$1" | tr / _)"; }
export -f get_log_file_name

# The inner script's $1 and $2 are its own arguments, expanded by the child bash.
# shellcheck disable=SC2016
printf '%s\0' "${runners[@]}" | xargs -0 -P "$(getconf _NPROCESSORS_ONLN)" -I{} bash -c '
  log_file="$1/$(get_log_file_name "$2")"
  start=$SECONDS
  if bash "$2" > "$log_file" 2>&1; then runner_outcome=ok; else runner_outcome=FAIL; fi
  echo "$runner_outcome $((SECONDS - start))s $2" >> "$1/status"
' _ "$log_dir" {}

for runner in "${runners[@]}"; do
  echo "::group::$(awk -v runner="$runner" '$3 == runner' "$log_dir/status")"
  cat "$log_dir/$(get_log_file_name "$runner")"
  echo "::endgroup::"
done
if grep '^FAIL ' "$log_dir/status"; then exit 1; fi
echo "${#runners[@]} runner(s) passed"

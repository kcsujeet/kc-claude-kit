#!/usr/bin/env bash
# Runs the plugins' test runners as CI jobs. Every top-level *.sh in plugins/<plugin>/tests/ is a
# runner. A runner listed in scripts/own-job-test-runners.txt gets a job of its own; a plugin's other
# runners share one job, run in parallel with the largest starting first. The handbook's sweep
# fixtures (kc-handbook/tests/run-sweeps.sh) are left out: CI runs them in their own steps. Run from
# the repo root.
#
# Usage: run-plugin-tests.sh --jobs
#          Prints the job list as a JSON array for a CI matrix: `<plugin>` for a plugin's shared job,
#          `<plugin>/<runner>.sh` for a listed runner. Exits 2 when a listed runner does not exist.
#        run-plugin-tests.sh <job>
#          Runs one job from that list. Each runner's output is printed whole in its own ::group::
#          block once all have finished, headed by its outcome, seconds taken and path. Exits 0 when
#          every runner passed, 1 when any failed (their outcome lines are printed last), 2 on a usage
#          error or a job with no runner.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -eq 1 ] || { echo "usage: $script_name --jobs | <job>" >&2; exit 2; }
own_job_list=scripts/own-job-test-runners.txt

# The runners listed in own-job-test-runners.txt, one `<plugin>/<runner>.sh` per line.
list_own_job_runners() { [ ! -f "$own_job_list" ] || awk '!/^#/ && NF { print $1 }' "$own_job_list"; }

# The runner a job names: `<plugin>/<runner>.sh` is plugins/<plugin>/tests/<runner>.sh.
get_runner_path() { printf 'plugins/%s/tests/%s' "${1%%/*}" "${1#*/}"; }

# A plugin's runners that share its job, largest first: not listed for a job of their own, not the
# handbook's sweeps.
list_shared_runners() {
  local own_job_runners runner runner_key
  own_job_runners=$(list_own_job_runners)
  while IFS= read -r runner; do
    [ "$runner" != plugins/kc-handbook/tests/run-sweeps.sh ] || continue
    runner_key="$1/$(basename "$runner")"
    ! printf '%s\n' "$own_job_runners" | grep -qxF "$runner_key" || continue
    echo "$runner"
  done < <(ls -S "plugins/$1"/tests/*.sh 2>/dev/null)
}

if [ "$1" = --jobs ]; then
  for runner in $(list_own_job_runners); do
    runner_path=$(get_runner_path "$runner")
    [ -f "$runner_path" ] || { echo "$script_name: $own_job_list lists $runner, but $runner_path does not exist" >&2; exit 2; }
  done
  {
    while IFS= read -r plugin; do
      [ -z "$(list_shared_runners "$plugin")" ] || echo "$plugin"
    done < <(find plugins -mindepth 3 -maxdepth 3 -path '*/tests/*.sh' -type f | cut -d/ -f2 | sort -u)
    list_own_job_runners
  } | jq -Rnc '[inputs]'
  exit 0
fi

job=$1
runners=()
case "$job" in
  */*.sh)
    runner_path=$(get_runner_path "$job")
    [ ! -f "$runner_path" ] || runners=("$runner_path")
    ;;
  *) while IFS= read -r runner; do runners+=("$runner"); done < <(list_shared_runners "$job") ;;
esac
[ "${#runners[@]}" -gt 0 ] || { echo "$script_name: no runner for job $job" >&2; exit 2; }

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

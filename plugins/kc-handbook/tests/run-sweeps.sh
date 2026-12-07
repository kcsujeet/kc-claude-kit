#!/usr/bin/env bash
# Runs every sweep fixture and compares the output with its expected.txt.
#
# Layout: tests/sweeps/<topic>.sh holds the topic's fixtures inline (lib/sweep-fixtures.sh writes
# them out); each fixture <sweep>[.<case>] is a folder of:
#   input.diff     the unified diff fed to skills/<topic>/scripts/<sweep>.sh
#   expected.txt   the exact output expected
#   repo/          optional: files the sweep reads as the repo root; the runner
#                  copies it to a temp dir and makes it a git work tree
#   untracked.txt  optional: paths under repo/ to leave untracked (one per line)
#   not-git        optional, empty: leave repo/ a plain folder, not a git work tree
#
# Usage: run-sweeps.sh [<plugin dir>]
#   The plugin whose skills' sweeps and fixtures are run; default is the plugin this runner is in.
#   kc-engineer's sweeps run through this one runner: run-sweeps.sh plugins/kc-engineer.
#
# Exits 1 and names each fixture whose output differs, 0 when all match.
set -euo pipefail

plugin_dir=$(cd "${1:-$(dirname "$0")/..}" && pwd)
tests_dir=$plugin_dir/tests
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

failures=0
fixture_count=0
# shellcheck source=lib/denied-system-temp.sh
. "$(dirname "$0")/lib/denied-system-temp.sh"
denied_temp_bin=$(kc_make_denied_temp_bin "$work_dir")
# shellcheck source=lib/sweep-fixtures.sh
. "$(dirname "$0")/lib/sweep-fixtures.sh"
fixtures_root="$work_dir/fixtures"
kc_write_sweep_fixtures "$tests_dir" "$fixtures_root"

for fixture_dir in "$fixtures_root"/*/*/; do
  [ -d "$fixture_dir" ] || continue
  fixture_dir=${fixture_dir%/}
  fixture_name=$(basename "$fixture_dir")
  # `<sweep>.<case>` is a further fixture of the sweep `<sweep>`.
  sweep_name=${fixture_name%%.*}
  topic=$(basename "$(dirname "$fixture_dir")")
  sweep_script="$plugin_dir/skills/$topic/scripts/$sweep_name.sh"
  # `_shared` fixtures test the topic-independent scripts in scripts/.
  if [ "$topic" = "_shared" ]; then sweep_script="$plugin_dir/scripts/$sweep_name.sh"; fi
  fixture_count=$((fixture_count + 1))

  if [ ! -f "$sweep_script" ]; then
    echo "FAIL $topic/$sweep_name: no script at skills/$topic/scripts/$sweep_name.sh"
    failures=$((failures + 1))
    continue
  fi

  # The diff is copied to a writable folder and the sweep runs with the system temp folder denied:
  # a sweep makes its scratch folder with kc_make_work_dir.
  diff_copy="$work_dir/$topic-$fixture_name.diff"
  cp "$fixture_dir/input.diff" "$diff_copy"
  sweep_args=("$diff_copy")
  if [ -d "$fixture_dir/repo" ]; then
    repo_copy="$work_dir/$topic-$fixture_name"
    cp -R "$fixture_dir/repo" "$repo_copy"
    if [ ! -f "$fixture_dir/not-git" ]; then
      git -C "$repo_copy" init -q
      untracked_list="$fixture_dir/untracked.txt"
      ( cd "$repo_copy" && find . -type f -not -path './.git/*' | sed 's|^\./||' ) | while IFS= read -r repo_file; do
        if [ -f "$untracked_list" ] && grep -qxF "$repo_file" "$untracked_list"; then continue; fi
        git -C "$repo_copy" add -- "$repo_file"
      done
    fi
    sweep_args+=("$repo_copy")
  fi

  actual_output="$work_dir/$topic-$fixture_name.out"
  if ! PATH="$denied_temp_bin:$PATH" bash "$sweep_script" "${sweep_args[@]}" > "$actual_output"; then
    echo "FAIL $topic/$fixture_name: script exited non-zero"
    failures=$((failures + 1))
    continue
  fi

  if diff -u "$fixture_dir/expected.txt" "$actual_output" > "$work_dir/diff.txt"; then
    echo "ok   $topic/$fixture_name"
  else
    echo "FAIL $topic/$fixture_name: output differs from expected.txt"
    sed 's/^/     /' "$work_dir/diff.txt"
    failures=$((failures + 1))
  fi
done

# The sweeps share one usage contract; check it once per script. The empty-diff
# run happens inside an empty git work tree, which the repo-aware sweeps default to.
# Lookups (scripts whose usage line takes no `<diff-file|->`) are checked for the
# exit-2 half only; run-lookups.sh covers their output.
empty_repo="$work_dir/empty-repo"
mkdir -p "$empty_repo"
git -C "$empty_repo" init -q
for sweep_script in "$plugin_dir"/skills/*/scripts/*.sh; do
  script_label=${sweep_script#"$plugin_dir"/skills/}
  set +e
  bash "$sweep_script" >/dev/null 2>&1
  usage_status=$?
  set -e
  if [ "$usage_status" -ne 2 ]; then
    echo "FAIL $script_label: expected exit 2 with no arguments, got $usage_status"
    failures=$((failures + 1))
  fi
  grep -qF '<diff-file|->' "$sweep_script" || continue
  stdin_output=$(cd "$empty_repo" && printf '' | bash "$sweep_script" - 2>&1) || {
    echo "FAIL $script_label: non-zero exit on an empty diff from stdin: $stdin_output"
    failures=$((failures + 1))
  }
done

echo "$fixture_count fixtures, $failures failure(s)"
[ "$failures" -eq 0 ]

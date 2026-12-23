#!/usr/bin/env bash
# Runs every scan fixture and compares the output with its expected.txt.
#
# Layout: tests/scans/<topic>.sh holds the topic's fixtures inline (lib/scan-fixtures.sh writes
# them out); each fixture <scan>[.<case>] is a folder of:
#   input.diff     the unified diff fed to skills/review/scans/<topic>/<scan>.sh
#   expected.txt   the exact output expected
#   repo/          optional: files the scan reads as the repo root; the runner
#                  copies it to a temp dir and makes it a git work tree
#   untracked.txt  optional: paths under repo/ to leave untracked (one per line)
#   not-git        optional, empty: leave repo/ a plain folder, not a git work tree
#
# Exits 1 and names each fixture whose output differs, 0 when all match.
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
tests_dir=$plugin_dir/tests
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

failures=0
fixture_count=0
# shellcheck source=lib/denied-system-temp.sh
. "$(dirname "$0")/lib/denied-system-temp.sh"
denied_temp_bin=$(kc_make_denied_temp_bin "$work_dir")
# shellcheck source=lib/scan-fixtures.sh
. "$(dirname "$0")/lib/scan-fixtures.sh"
fixtures_root="$work_dir/fixtures"
kc_write_scan_fixtures "$tests_dir" "$fixtures_root"

for fixture_dir in "$fixtures_root"/*/*/; do
  [ -d "$fixture_dir" ] || continue
  fixture_dir=${fixture_dir%/}
  fixture_name=$(basename "$fixture_dir")
  # `<scan>.<case>` is a further fixture of the scan `<scan>`.
  scan_name=${fixture_name%%.*}
  topic=$(basename "$(dirname "$fixture_dir")")
  scan_script="$plugin_dir/skills/review/scans/$topic/$scan_name.sh"
  fixture_count=$((fixture_count + 1))

  if [ ! -f "$scan_script" ]; then
    echo "FAIL $topic/$scan_name: no script at skills/review/scans/$topic/$scan_name.sh"
    failures=$((failures + 1))
    continue
  fi

  # The diff is copied to a writable folder and the scan runs with the system temp folder denied:
  # a scan makes its scratch folder with kc_make_work_dir.
  diff_copy="$work_dir/$topic-$fixture_name.diff"
  cp "$fixture_dir/input.diff" "$diff_copy"
  scan_args=("$diff_copy")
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
    scan_args+=("$repo_copy")
  fi

  actual_output="$work_dir/$topic-$fixture_name.out"
  if ! PATH="$denied_temp_bin:$PATH" bash "$scan_script" "${scan_args[@]}" > "$actual_output"; then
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

# The scans share one usage contract; check it once per script. The empty-diff
# run happens inside an empty git work tree, which the repo-aware scans default to.
empty_repo="$work_dir/empty-repo"
mkdir -p "$empty_repo"
git -C "$empty_repo" init -q
for scan_script in "$plugin_dir"/skills/review/scans/*/*.sh; do
  script_label=${scan_script#"$plugin_dir"/skills/review/}
  set +e
  bash "$scan_script" >/dev/null 2>&1
  usage_status=$?
  set -e
  if [ "$usage_status" -ne 2 ]; then
    echo "FAIL $script_label: expected exit 2 with no arguments, got $usage_status"
    failures=$((failures + 1))
  fi
  grep -qF '<diff-file|->' "$scan_script" || continue
  stdin_output=$(cd "$empty_repo" && printf '' | bash "$scan_script" - 2>&1) || {
    echo "FAIL $script_label: non-zero exit on an empty diff from stdin: $stdin_output"
    failures=$((failures + 1))
  }
done

echo "$fixture_count fixtures, $failures failure(s)"
[ "$failures" -eq 0 ]

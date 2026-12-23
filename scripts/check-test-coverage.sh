#!/usr/bin/env bash
# Fails when a plugin script has no test, so "every script is tested" stays true as scripts are
# added. Run from the repo root (CI does, on every PR). A script under plugins/ (not in tests/ or
# evals/) counts as tested when a file in its plugin's tests/ names it.
#
# Prints one line per untested script and exits 1 when there is any, 0 otherwise.
set -euo pipefail

untested=0
while IFS= read -r script_path; do
  [ -n "$script_path" ] || continue
  tests_dir=$(cut -d/ -f1-2 <<< "$script_path")/tests
  script_name=$(basename "$script_path" .sh)
  if ! grep -rqsE "(^|[^A-Za-z0-9_-])$script_name(\.sh)?([^A-Za-z0-9_-]|$)" "$tests_dir" --include='*.sh'; then
    echo "$script_path has no test (add one under its plugin's tests/)"
    untested=$((untested + 1))
  fi
done < <(git ls-files 'plugins/*.sh' | grep -vE '/(tests|evals)/')

if [ "$untested" -gt 0 ]; then
  echo "$untested untested script(s)" >&2
  exit 1
fi
echo "test coverage: every plugin script has a test"

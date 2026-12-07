#!/usr/bin/env bash
# testing §T21: a test that mocks a module of the project itself (a sibling hook, a store, a permission
# check, a service class) instead of running it with real state. The mock freezes the module's shape
# and skips the path the app really runs, so the test passes on code the app would fail. Mock only
# what the project does not own (the network, the clock, the browser, a third-party SDK); set the
# project's own state through its real setup (a store's setter, a fixture, a factory).
#
# Usage: in-repo-mocks.sh <diff-file|-> [repo-root]
# Lists the lines the diff adds in test files that mock the project's own code:
#   - `jest.mock(` / `vi.mock(` / `mock.module(` of a relative path, or of an alias (`@/`, `~/`, `#`);
#   - Ruby `allow_any_instance_of(` / `expect_any_instance_of(`;
#   - Python `patch("<pkg>.` where <pkg> is a folder at repo-root (default: the current directory).
# Prints `path:line: text` per hit. Built for recall: each hit gets a verdict (replace it with real
# state, or why this module cannot run in a test). Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}

kc_added_lines "$1" | KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ ENVIRON["KC_TEST"]' | while IFS=$'\t' read -r path line text; do
  if printf '%s\n' "$text" | grep -qE "(jest|vi)\.mock\([[:space:]]*['\"\`](\.{1,2}/|@/|~/|#)|mock\.module\([[:space:]]*['\"\`](\.{1,2}/|@/|~/|#)|(allow|expect)_any_instance_of\("; then
    printf '%s:%s: %s\n' "$path" "$line" "$text"
    continue
  fi
  package=$(printf '%s\n' "$text" | sed -nE "s/^.*patch(\.object)?\([[:space:]]*['\"]([A-Za-z_][A-Za-z0-9_]*)\..*$/\2/p")
  if [ -n "$package" ] && [ -d "$repo_root/$package" ]; then
    printf '%s:%s: %s\n' "$path" "$line" "$text"
  fi
done

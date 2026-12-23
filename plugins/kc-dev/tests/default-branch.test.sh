#!/usr/bin/env bash
# Tests scripts/default-branch.sh: the branch origin names comes first, then main, then master, then nothing.
set -u

script="$(cd "$(dirname "$0")/.." && pwd)/scripts/default-branch.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

failures=0
expect() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1: expected '$2', got '$3'"; failures=$((failures + 1)); fi
}
# print_default <folder>: what the script prints, then its exit status.
print_default() { printf '%s %s' "$(bash "$script" "$1" 2> /dev/null)" "$(bash "$script" "$1" > /dev/null 2>&1; echo $?)"; }
g() { git -C "$work_dir/repo" -c user.name=t -c user.email=t@example.test "$@"; }

git init -q -b work "$work_dir/repo"
g commit -q --allow-empty -m base
expect "no default branch exits 1" " 1" "$(print_default "$work_dir/repo")"
g branch master
expect "a local master" "master 0" "$(print_default "$work_dir/repo")"
g branch main
expect "main before master" "main 0" "$(print_default "$work_dir/repo")"
g update-ref refs/remotes/origin/master HEAD
expect "origin's branch before a local one" "origin/master 0" "$(print_default "$work_dir/repo")"
g update-ref refs/remotes/origin/main HEAD
expect "origin's main before its master" "origin/main 0" "$(print_default "$work_dir/repo")"
g update-ref refs/remotes/origin/trunk HEAD
g symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
expect "the branch origin names comes first" "origin/trunk 0" "$(print_default "$work_dir/repo")"
g update-ref -d refs/remotes/origin/trunk
expect "a named branch that is gone is passed over" "origin/main 0" "$(print_default "$work_dir/repo")"
expect "without a folder it reads the current one" "origin/main" "$(cd "$work_dir/repo" && bash "$script")"
expect "a missing folder exits 1" " 1" "$(print_default "$work_dir/none")"

[ "$failures" -eq 0 ] && echo "all passed"
exit $((failures > 0))

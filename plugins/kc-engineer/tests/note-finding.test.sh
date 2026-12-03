#!/usr/bin/env bash
# Tests skills/shape-the-change/scripts/note-finding.sh: it appends "unit<TAB>reason" to the current branch's
# findings file beside its shape file, one line per call, and refuses a missing argument or a detached head.
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
script="$plugin_dir/skills/shape-the-change/scripts/note-finding.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

failures=0
passes=0
expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; passes=$((passes + 1)); else echo "FAIL $1: expected '$2', got '$3'"; failures=$((failures + 1)); fi; }

repo="$work_dir/shop"
git init -q -b main "$repo"
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
git -C "$repo" checkout -q -b feature/totals
findings="$repo/.git/kc-shape/feature/totals.findings"

(cd "$repo" && bash "$script" "checkout form" "label missing" >/dev/null); expect "a first call exits 0" 0 $?
(cd "$repo" && bash "$script" "checkout form" "total wrong" >/dev/null)
expect "two calls make two lines" 2 "$(wc -l < "$findings" | tr -d ' ')"
expect "a line is the unit, a tab, the reason" "checkout form	label missing" "$(head -n 1 "$findings")"
(cd "$repo" && bash "$script" "report" "tab	inside" >/dev/null)
expect "a tab inside the reason becomes a space" "report	tab inside" "$(tail -n 1 "$findings")"
(cd "$repo" && bash "$script" "only-unit" >/dev/null 2>&1); expect "a missing reason exits 2" 2 $?
(cd "$repo" && bash "$script" " " "reason" >/dev/null 2>&1); expect "a blank unit exits 2" 2 $?
git -C "$repo" checkout -q --detach
(cd "$repo" && bash "$script" "unit" "reason" >/dev/null 2>&1); expect "a detached head exits 2" 2 $?
expect "the failed calls wrote nothing" 3 "$(wc -l < "$findings" | tr -d ' ')"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

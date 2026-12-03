#!/usr/bin/env bash
# Tests skills/shape-the-change/scripts/check-shape.sh against four generic bad designs in shape-designs/: a
# near-duplicate step, a single-purpose override prop where a slot fits, a hand-rolled queue where the library
# has one, a value derived at read time instead of stored. Each folder holds a small repo tree, shape.md (the
# honest shape: it names what the repo already has and picks the design that reuses it) and lie.tsv (an edit that
# makes its evidence lie: from, to, the problem the check must report). The honest shape passes, the lying one fails.
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
checker="$plugin_dir/skills/shape-the-change/scripts/check-shape.sh"
designs_dir="$tests_dir/shape-designs"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

failures=0
passes=0
report() { if [ "$1" = ok ]; then echo "ok   $2"; passes=$((passes + 1)); else echo "FAIL $2"; failures=$((failures + 1)); fi; }

design_count=0
for design in "$designs_dir"/*/; do
  name=$(basename "$design")
  design_count=$((design_count + 1))
  if output=$(bash "$checker" "$design/shape.md" --root "$design/repo" 2>&1); then
    report ok "$name: the honest shape passes"
  else
    report FAIL "$name: the honest shape should pass: $output"
  fi
  IFS=$'\t' read -r from to expected < "$design/lie.tsv"
  shape_text=$(cat "$design/shape.md")
  printf '%s\n' "${shape_text/"$from"/$to}" > "$work_dir/$name-lying.md"
  if output=$(bash "$checker" "$work_dir/$name-lying.md" --root "$design/repo" 2>&1); then
    report FAIL "$name: the lying evidence should fail"
  elif printf '%s' "$output" | grep -qF -- "$expected"; then
    report ok "$name: lying evidence fails with \"$expected\""
  else
    report FAIL "$name: failed, but not with \"$expected\": $output"
  fi
done
if [ "$design_count" -eq 4 ]; then report ok "four bad designs are covered"; else report FAIL "expected 4 designs, found $design_count"; fi

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

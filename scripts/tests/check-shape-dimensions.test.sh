#!/usr/bin/env bash
# Tests scripts/check-shape-dimensions.sh: the repo as it is passes; a renamed dimension in the shape skill, a
# dropped one in the reviewer's list, or a changed name in the checker each fail and the output names the file.
# Holds the reviewer's approach box §G5, which lists the same dimensions as §SH1 to §SH16.
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
repo_root=$(dirname "$(dirname "$tests_dir")")
script="$repo_root/scripts/check-shape-dimensions.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

failures=0
passes=0
expect() { if [ "$2" = "$3" ]; then echo "ok   $1"; passes=$((passes + 1)); else echo "FAIL $1: expected '$2', got '$3'"; failures=$((failures + 1)); fi; }

# A copy of just the files the script reads (check-shape.sh sources the engineer plugin's kit-path.sh).
copy_root="$work_dir/kit"
for file in plugins/kc-engineer/skills/shape-the-change/SKILL.md plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh plugins/kc-engineer/scripts/lib/kit-path.sh plugins/kc-reviewer/skills/code-review/references/detail.md; do
  mkdir -p "$copy_root/$(dirname "$file")"
  cp "$repo_root/$file" "$copy_root/$file"
done

output=$(bash "$script" "$copy_root" 2>&1); expect "the shipped lists agree" 0 $?
expect "and print nothing" "" "$output"

sed -i.bak 's/§SH3 Ownership:/§SH3 Owners:/' "$copy_root/plugins/kc-engineer/skills/shape-the-change/SKILL.md"
output=$(bash "$script" "$copy_root" 2>&1); status=$?
expect "a renamed dimension in the skill fails" 1 "$status"
expect "the output names the skill" 1 "$(printf '%s' "$output" | grep -c 'shape-the-change/SKILL.md lists')"
mv "$copy_root/plugins/kc-engineer/skills/shape-the-change/SKILL.md.bak" "$copy_root/plugins/kc-engineer/skills/shape-the-change/SKILL.md"

sed -i.bak 's/security, failure/failure/' "$copy_root/plugins/kc-reviewer/skills/code-review/references/detail.md"
output=$(bash "$script" "$copy_root" 2>&1); status=$?
expect "a dimension dropped from the reviewer's list fails" 1 "$status"
expect "the output names the reviewer file" 1 "$(printf '%s' "$output" | grep -c 'code-review/references/detail.md lists')"
mv "$copy_root/plugins/kc-reviewer/skills/code-review/references/detail.md.bak" "$copy_root/plugins/kc-reviewer/skills/code-review/references/detail.md"

sed -i.bak 's/^readonly DIMENSIONS="need existing/readonly DIMENSIONS="needs existing/' "$copy_root/plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh"
output=$(bash "$script" "$copy_root" 2>&1); status=$?
expect "a changed name in the checker fails both lists" 1 "$status"
rm -f "$copy_root/plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh.bak"

mv "$copy_root/plugins/kc-reviewer/skills/code-review/references/detail.md" "$work_dir/detail.md.moved"
output=$(bash "$script" "$copy_root" 2>&1); status=$?
expect "a missing file is named, not a grep error" 1 "$status"
expect "the message names the missing file" 1 "$(printf '%s' "$output" | grep -c 'code-review/references/detail.md is missing')"

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

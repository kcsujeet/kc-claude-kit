#!/usr/bin/env bash
# Tests scripts/tree-changes.sh: the files that differ between two trees, one per line; nothing for equal trees;
# the version files the kit's commit step rewrites left out; an unknown tree is a usage error.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
scripts_dir="$(dirname "$tests_dir")/scripts"

repo="$work_dir/repo"
git init -q -b main "$repo"
mkdir -p "$repo/plugins/shop/.claude-plugin" "$repo/.claude-plugin" "$repo/src"
printf 'one\n' > "$repo/src/a.txt"
printf '{"version": "1.0.0"}\n' > "$repo/plugins/shop/.claude-plugin/plugin.json"
printf '{"plugins": []}\n' > "$repo/.claude-plugin/marketplace.json"
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m base
get_changes() { (cd "$repo" && bash "$scripts_dir/tree-changes.sh" "$@"); }
get_now_tree() { (cd "$repo" && bash "$scripts_dir/tree-hash.sh"); }
base=$(get_now_tree)

expect_eq "equal trees list nothing" "" "$(get_changes "$base" "$(get_now_tree)")"

printf 'two\n' >> "$repo/src/a.txt"
printf 'new\n' > "$repo/src/b.txt"
expect_eq "an edit and a new file are listed" "src/a.txt src/b.txt" "$(get_changes "$base" "$(get_now_tree)" | paste -sd ' ' -)"

rm "$repo/src/a.txt"
expect_eq "a deleted file is listed" "src/a.txt src/b.txt" "$(get_changes "$base" "$(get_now_tree)" | paste -sd ' ' -)"

run_git_in "$repo" checkout -q -- .
rm -f "$repo/src/b.txt"
printf '{"version": "1.0.1"}\n' > "$repo/plugins/shop/.claude-plugin/plugin.json"
printf '{"plugins": [1]}\n' > "$repo/.claude-plugin/marketplace.json"
expect_eq "a version bump alone lists nothing" "" "$(get_changes "$base" "$(get_now_tree)")"
printf 'three\n' >> "$repo/src/a.txt"
expect_eq "a version bump beside a real change lists only the change" "src/a.txt" "$(get_changes "$base" "$(get_now_tree)")"

last_status=0
get_changes "$base" 0000000000000000000000000000000000000000 > /dev/null 2>&1 || last_status=$?
expect_eq "an unknown tree is a usage error" 2 "$last_status"

finish

#!/usr/bin/env bash
# Tests that a release bump keeps the review (self-correct-record.sh check): the version line and the changelog are
# not reviewed work, so the record of the content before the bump still stands. Any other change voids it.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
record_script="$(dirname "$tests_dir")/scripts/self-correct-record.sh"
export KC_SELF_CORRECT_DIR="$work_dir/records"
mkdir -p "$KC_SELF_CORRECT_DIR"
repo="$work_dir/repo"
git init -q -b main "$repo"
mkdir -p "$repo/shop/.claude-plugin"
printf '{\n  "name": "shop",\n  "version": "1.4.0",\n  "hooks": "hooks.json"\n}\n' > "$repo/shop/.claude-plugin/plugin.json"
printf '# Changelog\n' > "$repo/CHANGELOG.md"
echo 'total=1' > "$repo/cart.sh"
run_git_in "$repo" add -A && run_git_in "$repo" commit -q -m reviewed
reviewed_tree=$(git -C "$repo" rev-parse 'HEAD^{tree}')
printf 'tree=%s\nclean=yes\n' "$reviewed_tree" > "$KC_SELF_CORRECT_DIR/$reviewed_tree"

seq -f '  "field%g": "a value long enough to fill the pipe between two commands",' 5000 > "$work_dir/many-lines.txt"

# commit_and_check <file> <sed script>: changes one file over the reviewed commit; prints whether a clean record stands.
commit_and_check() {
  run_git_in "$repo" checkout -q -f main
  run_git_in "$repo" checkout -q -B try
  sed "$2" "$repo/$1" > "$work_dir/changed" && cp "$work_dir/changed" "$repo/$1"
  run_git_in "$repo" commit -qam try
  if (cd "$repo" && bash "$record_script" check "$(git rev-parse 'HEAD^{tree}')" --clean > /dev/null); then echo stands; else echo void; fi
}
expect_eq "a version bump keeps the review" stands "$(commit_and_check shop/.claude-plugin/plugin.json 's/1.4.0/1.4.1/')"
expect_eq "so does its changelog line" stands "$(commit_and_check CHANGELOG.md 's/Changelog/Changelog 1.4.1: totals/')"
expect_eq "another field of the manifest needs a review" void "$(commit_and_check shop/.claude-plugin/plugin.json 's/hooks.json/other.json/')"
expect_eq "so does a version bump with another field changed" void "$(commit_and_check shop/.claude-plugin/plugin.json 's/1.4.0/1.4.1/;s/hooks.json/other.json/')"
expect_eq "so does a manifest with thousands of new lines" void "$(commit_and_check shop/.claude-plugin/plugin.json "s/1.4.0/1.4.1/;3r $work_dir/many-lines.txt")"
expect_eq "so does a code change" void "$(commit_and_check cart.sh 's/1/2/')"
printf 'tree=%s\nclean=no\n' "$reviewed_tree" > "$KC_SELF_CORRECT_DIR/$reviewed_tree"
expect_eq "a bump of content that was not clean is not clean" void "$(commit_and_check shop/.claude-plugin/plugin.json 's/1.4.0/1.4.1/')"

finish

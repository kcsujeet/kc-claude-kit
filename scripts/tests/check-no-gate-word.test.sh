#!/usr/bin/env bash
# Tests scripts/check-no-gate-word.sh: the banned word fails in every form (plain, plural, past
# tense, capitalised, upper case, inside a hyphen, underscore or slash name, and in a file name), a
# word that merely contains its letters passes, CHANGELOG.md files and the restructure plan are
# skipped, binary files are not read, and a folder that is not a git work tree is a usage error.
set -euo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/check-no-gate-word.sh"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
passed=0 failed=0
expect_eq() {
  if [ "$2" = "$3" ]; then passed=$((passed + 1)); echo "ok   $1"; else failed=$((failed + 1)); echo "FAIL $1"; echo "     expected: $2"; echo "     actual:   $3"; fi
}
banned="ga""te"
capital="G${banned#g}"
upper=$(printf '%s' "$banned" | tr '[:lower:]' '[:upper:]')

repo=$work_dir/repo
reset() {
  rm -rf "$repo"
  mkdir -p "$repo/docs" "$repo/sub"
  git -C "$repo" init -q
}
# Tracks everything in the repo, then runs the check.
run_check() {
  git -C "$repo" add -A
  status=0
  output=$(bash "$script" "$repo" 2>&1) || status=$?
}

reset
printf 'The design is simple.\nAn aggregate, a delegate and an investigate step navigate.\nA gatekeeper opens.\n' > "$repo/README.md"
run_check
expect_eq "words that only contain its letters pass" 0 "$status"

for text in "a $banned here" "two ${banned}s" "it was ${banned}d" "Capital ${capital}" "SHOUT ${upper}" "the ${banned}-driven fix" "kc-${banned}s plugin" "a ${banned}_report name" "path/${banned}/x" "ga""ting the list"; do
  reset
  printf 'one\n%s\n' "$text" > "$repo/sub/note.md"
  run_check
  expect_eq "fails on: $text" 1 "$status"
done

reset
printf 'one\ntwo %s\n' "$banned" > "$repo/sub/note.md"
run_check
expect_eq "it names the file and line" "sub/note.md:2: two $banned" "$(printf '%s\n' "$output" | head -n 1)"

reset
printf 'fine\n' > "$repo/sub/select-${banned}s.sh"
run_check
expect_eq "a file name holding the word fails" 1 "$status"
expect_eq "and says so" "sub/select-${banned}s.sh: the file name holds the banned word" "$(printf '%s\n' "$output" | head -n 1)"

reset
printf 'a %s\n' "$banned" > "$repo/CHANGELOG.md"
printf 'a %s\n' "$banned" > "$repo/sub/CHANGELOG.md"
printf 'a %s\n' "$banned" > "$repo/docs/restructure-plan.md"
run_check
expect_eq "CHANGELOG.md files and the restructure plan are skipped" 0 "$status"

reset
printf 'run scripts/check-no-%s-word.sh\n' "$banned" > "$repo/README.md"
run_check
expect_eq "the check's own name may be written" 0 "$status"

reset
printf 'a %s\0b\n' "$banned" > "$repo/sub/data.bin"
run_check
expect_eq "a binary file is not read" 0 "$status"

reset
printf 'a %s\n' "$banned" > "$repo/untracked.md"
git -C "$repo" add -A
git -C "$repo" rm -q --cached untracked.md
status=0; bash "$script" "$repo" > /dev/null 2>&1 || status=$?
expect_eq "an untracked file is not read" 0 "$status"

status=0; bash "$script" "$work_dir/none" > /dev/null 2>&1 || status=$?
expect_eq "a folder that is not a git work tree is a usage error" 2 "$status"

echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]

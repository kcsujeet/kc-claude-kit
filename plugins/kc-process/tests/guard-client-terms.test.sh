#!/usr/bin/env bash
# Tests scripts/guard-client-terms.sh: in a public repo (hand-off checklist front matter `public: true`), a `git push`
# is denied while the lines its branch adds name a private client term; a clean branch, a repo that is not public, a
# machine with no terms file, a term inside a longer word and a removed line all pass. `scan` is the same check on a
# diff file. Each hook case runs with jq and through the sed fallback. Real repos in a temp folder.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
guard="$scripts/guard-client-terms.sh"
require_jq
unset CLAUDE_PLUGIN_ROOT CLAUDE_CONFIG_DIR

terms_file=$work_dir/terms.txt
printf '# private list\n\nAcmeCorp\r\nwidget shop\n' > "$terms_file"
export KC_CLIENT_TERMS=$terms_file

repo="$work_dir/repo"
git init -q -b main "$repo"
mkdir -p "$repo/.claude" "$repo/docs"
printf -- '---\npublic: true\n---\n\n# Hand-off\n' > "$repo/.claude/hand-off-checklist.md"
printf 'base\nremoved AcmeCorp line\n' > "$repo/docs/a.md"
run_git_in "$repo" add .
run_git_in "$repo" commit -q -m base
git -C "$repo" update-ref refs/remotes/origin/main HEAD
git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
run_git_in "$repo" switch -q -c feature

printf 'base\nA rule for a shop and its orders\n' > "$repo/docs/a.md"
run_git_in "$repo" commit -q -am "neutral"
expect_hook_verdict "$guard" allow "a push whose added lines name no term" "git push -u origin feature" "$repo"

printf 'base\nSeen at the acmecorp checkout\nReading acmecorps is fine\nA widget shop page\n' > "$repo/docs/a.md"
run_git_in "$repo" commit -q -am "names a term"
expect_hook_verdict "$guard" deny "a push whose added line names a client term" "git push -u origin feature" "$repo"
expect_contains "the block names the term" 'names client term' "$last_hook_output"
expect_contains "the block names the first term" 'AcmeCorp' "$last_hook_output"
expect_contains "a multi-word term is matched" 'widget shop' "$last_hook_output"
expect_not_contains "a term inside a longer word is not a hit" 'acmecorps' "$last_hook_output"
expect_hook_verdict "$guard" deny "the push after a cd into the repo is held too" "cd $repo && git push" "$work_dir"
expect_hook_verdict "$guard" allow "a command that is not a push is not held" "git status" "$repo"
expect_hook_verdict "$guard" allow "a commit message that names git push is not a push" 'git commit -m \"git push AcmeCorp\"' "$repo"

KC_CLIENT_TERMS=$work_dir/no-such-terms.txt expect_hook_verdict "$guard" allow "with no terms file nothing is checked" "git push -u origin feature" "$repo"

printf -- '---\nname: kit\n---\n' > "$repo/.claude/hand-off-checklist.md"
expect_hook_verdict "$guard" allow "a repo that is not public is not checked" "git push -u origin feature" "$repo"
printf -- '---\nname: kit\n---\npublic: true\n' > "$repo/.claude/hand-off-checklist.md"
expect_hook_verdict "$guard" allow "public: true in the body, not the front matter, is not public" "git push -u origin feature" "$repo"
printf -- '---\npublic: true\n---\n' > "$repo/.claude/hand-off-checklist.md"
expect_hook_verdict "$guard" deny "public: true in the front matter is" "git push -u origin feature" "$repo"

# scan: the same check on a diff file.
public_diff=$work_dir/public.diff
printf -- '--- a/rules.md\n+++ b/rules.md\n+- [ ] §B13 A new kind of actor\n+- **WF14.** Seen at the acmecorp checkout\n+Reading acmecorps is fine, not a whole word\n+# private list\n- removed AcmeCorp line\n--- a/plugin/tests/rules.test.sh\n+++ b/plugin/tests/rules.test.sh\n+echo held widget shop\n' > "$public_diff"
scan_status=0; scan_output=$(bash "$guard" scan "$public_diff") || scan_status=$?
expect_eq "scan: a client term in a diff exits 1" 1 "$scan_status"
expect_contains "scan: it names the diff, the line and the term" "$public_diff: line 4 names client term \"AcmeCorp\"" "$scan_output"
expect_contains "scan: a multi-word term is matched" "$public_diff: line 10 names client term \"widget shop\"" "$scan_output"
expect_eq "scan: a term inside a longer word and a removed line are not hits" 2 "$(printf '%s\n' "$scan_output" | grep -c 'names client term')"
expect_eq "scan: with no terms file the check is skipped" 0 "$(KC_CLIENT_TERMS=$work_dir/no-such-terms.txt bash "$guard" scan "$public_diff" > /dev/null; echo $?)"
expect_eq "scan: --terms names another file" 1 "$(bash "$guard" scan "$public_diff" --terms "$terms_file" > /dev/null; echo $?)"
printf -- '--- a/rules.md\n+++ b/rules.md\n+- **WF14.** The look-back lists\n' > "$work_dir/clean.diff"
expect_eq "scan: a clean diff passes" 0 "$(bash "$guard" scan "$work_dir/clean.diff" > /dev/null; echo $?)"
expect_eq "scan: an unreadable diff is a usage error" 2 "$(bash "$guard" scan "$work_dir/none.diff" > /dev/null 2>&1; echo $?)"

finish

#!/usr/bin/env bash
# Tests scripts/guard-lesson-ledger.sh: in a repo whose hand-off checklist has ledger: true, a push,
# gh pr create or gh pr merge on a feature branch is denied until the branch's ledger folder passes
# feedback-ledger.sh check and ticks every box of kc-process:look-back's Checklist. Real repos in a temp
# folder; each case runs with jq and through the sed fallback.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
# shellcheck source=lib/process-plan.sh
. "$tests_dir/lib/process-plan.sh"
require_jq
# The stale-session cases at the end set these themselves; the others must not depend on the session running the test.
unset CLAUDE_PLUGIN_ROOT CLAUDE_CONFIG_DIR

run_git_in() { local repo=$1; shift; git -C "$repo" -c user.name=t -c user.email=t@example.test "$@"; }
make_repo() {
  local repo=$1 front_matter=$2
  git init -q -b main "$repo"
  mkdir -p "$repo/.claude"
  printf '%s\n\n# Checklist\n' "$front_matter" > "$repo/.claude/hand-off-checklist.md"
  run_git_in "$repo" add .
  run_git_in "$repo" commit -q -m base
  run_git_in "$repo" switch -q -c lesson-branch
}
lesson_repo="$work_dir/lesson"
make_repo "$lesson_repo" $'---\nledger: true\n---'
plain_repo="$work_dir/plain"
make_repo "$plain_repo" $'---\ndrafts: true\n---'
export KC_LEDGER_DIR="$work_dir/ledger"
check_verdict() { expect_hook_verdict "$scripts/guard-lesson-ledger.sh" "$1" "$2" "$3" "${4:-$lesson_repo}"; }

check_verdict allow "allowed: a command that is not a hand-off" "git status"
check_verdict allow "allowed: a push in a repo with no ledger in its checklist" "git push -u origin lesson-branch" "$plain_repo"

check_verdict deny "blocked: a push with no ledger folder" "git push -u origin lesson-branch"
expect_contains "it names the missing files" "is missing: feedback.tsv ledger.tsv checklist.md" "$last_hook_output"
expect_contains "it names the user's skip phrase" 'prefix the command with KC_LEDGER_SKIP=1' "$last_hook_output"
check_verdict deny "blocked: gh pr create with no ledger folder" "gh pr create --fill"
check_verdict deny "blocked: gh pr merge with no ledger folder" "gh pr merge 5 --squash"
check_verdict allow "allowed: a push of the default branch" "git push origin main" "$work_dir"
expect_token_needs_typed_words "$scripts/guard-lesson-ledger.sh" KC_LEDGER_SKIP=1 "skip ledger" "git push -u origin lesson-branch" "$lesson_repo"

mkdir -p "$KC_LEDGER_DIR"
printf 'F1\ttyped\tnew code had no precedent\n' > "$KC_LEDGER_DIR/feedback.tsv"
printf 'F1\tone-off\tthis one is settled for one file\n' > "$KC_LEDGER_DIR/ledger.tsv"
printf -- '- [x] §LB1 named without tokens\n- [x] §LB2 ladder\n- [ ] §LB3 examples\n- [x] §LB4 widened\n- [x] §LB5 class\n' > "$KC_LEDGER_DIR/checklist.md"
check_verdict deny "blocked: a Checklist box that is not ticked" "git push -u origin lesson-branch"
expect_contains "it names the box" "box §LB3 of the kc-process:look-back Checklist is not ticked" "$last_hook_output"

printf -- '- [x] §LB1 a\n- [x] §LB2 b\n- [x] §LB3 c\n- [x] §LB4 d\n- [x] §LB5 e\n- [x] §LB6 f\n- [x] §LB7 g\n- [x] §LB8 h\n- [x] §LB9 i\n- [x] §LB10 j\n' > "$KC_LEDGER_DIR/checklist.md"
printf 'F1\tone-off\tthis one is settled for one file\nF9\tone-off\tnot on the list\n' > "$KC_LEDGER_DIR/ledger.tsv"
check_verdict deny "blocked: a ledger that fails feedback-ledger.sh check" "git push -u origin lesson-branch"
expect_contains "it names the ledger problem" "feedback-ledger.sh check:" "$last_hook_output"
# The person's approved plan decides the ledger for the branch: skip passes the push, do keeps it held.
plan_transcript="$work_dir/plan-transcript.jsonl"
write_approved_plan "$lesson_repo" "$plan_transcript" .claude ledger skip
expect_hook_verdict "$scripts/guard-lesson-ledger.sh" allow "allowed: the approved plan's ledger skip" "git push -u origin lesson-branch" "$lesson_repo" "$plan_transcript"
expect_hook_verdict "$scripts/guard-lesson-ledger.sh" allow "allowed: the plan read is that of the repo a cd enters" "cd $lesson_repo && git push -u origin lesson-branch" "$work_dir" "$plan_transcript"
write_approved_plan "$lesson_repo" "$plan_transcript" .claude ledger "do"
expect_hook_verdict "$scripts/guard-lesson-ledger.sh" deny "blocked: the approved plan's ledger do" "git push -u origin lesson-branch" "$lesson_repo" "$plan_transcript"
write_approved_plan "$lesson_repo" "$work_dir/unused.jsonl" .claude ledger skip
{ typed_entry "do the task"; typed_entry "keep going"; } > "$plan_transcript"
expect_hook_verdict "$scripts/guard-lesson-ledger.sh" deny "blocked: a plan the person never approved skips nothing" "git push -u origin lesson-branch" "$lesson_repo" "$plan_transcript"
rm -rf "$(git -C "$lesson_repo" rev-parse --path-format=absolute --git-path kc-plan)"

printf 'F1\tone-off\tthis one is settled for one file\n' > "$KC_LEDGER_DIR/ledger.tsv"
check_verdict allow "allowed: a complete ledger and every box ticked" "git push -u origin lesson-branch"
check_verdict allow "allowed: gh pr create with a complete ledger" "gh pr create --fill"
check_verdict allow "allowed: gh pr merge with a complete ledger" "gh pr merge 5 --squash"

# The guard never runs a held-by test (each runs twice, which can pass the hook's time limit): it asks
# feedback-ledger.sh check for recorded runs only.
mkdir -p "$work_dir/stub-plugins"
cp -R "$(dirname "$(dirname "$scripts")")/kc-process" "$(dirname "$(dirname "$scripts")")/kc-reviewer" "$work_dir/stub-plugins/"
stub_scripts="$work_dir/stub-plugins/kc-process/scripts"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" > "%s"\n' "$work_dir/ledger-check-args" > "$stub_scripts/feedback-ledger.sh"
expect_hook_verdict "$stub_scripts/guard-lesson-ledger.sh" allow "the guard with a stub ledger check" "git push -u origin lesson-branch" "$lesson_repo"
expect_contains "the guard asks the ledger check for recorded held-by runs only" "--held-by-cache-only" "$(cat "$work_dir/ledger-check-args")"

# A repo with no base branch still reaches the ledger check (an empty argument list under set -u).
nobase_repo="$work_dir/nobase"
git init -q -b lesson-feature "$nobase_repo"
mkdir -p "$nobase_repo/.claude"
printf -- '---\nledger: true\n---\n' > "$nobase_repo/.claude/hand-off-checklist.md"
run_git_in "$nobase_repo" add .
run_git_in "$nobase_repo" commit -q -m base
printf 'F1\tone-off\tx\nF9\tone-off\tnot on the list\n' > "$KC_LEDGER_DIR/ledger.tsv"
check_verdict deny "blocked: a failing ledger is still checked in a repo with no base branch" "git push -u origin lesson-feature" "$nobase_repo"
expect_contains "it names the ledger problem" "feedback-ledger.sh check:" "$last_hook_output"
printf 'F1\tone-off\tx\n' > "$KC_LEDGER_DIR/ledger.tsv"
check_verdict allow "allowed: a complete ledger in a repo with no base branch" "git push -u origin lesson-feature" "$nobase_repo"

# Armed only on a branch that carries lessons: a name starting with lesson, or an added box line.
complete_ledger=$KC_LEDGER_DIR
export KC_LEDGER_DIR="$work_dir/ledger-none"
run_git_in "$lesson_repo" switch -q -c add-widget main
check_verdict allow "allowed: a push of a branch that is not a lesson branch and adds no box" "git push -u origin add-widget"
check_verdict allow "allowed: a PR from a non-lesson branch with no new box" "gh pr create --fill"
printf -- '- [x] ticked already\n- [ ] §LB1 a changed line\n' > "$lesson_repo/notes.md"
run_git_in "$lesson_repo" add notes.md
run_git_in "$lesson_repo" commit -q -m "add a box"
check_verdict deny "blocked: a push of a branch whose diff adds a box line, with no ledger" "git push -u origin add-widget"
run_git_in "$lesson_repo" switch -q lesson-branch
run_git_in "$lesson_repo" branch -q -D add-widget
run_git_in "$lesson_repo" switch -q -c lessons/two main
check_verdict deny "blocked: a lessons/ branch with no ledger" "git push -u origin lessons/two"
run_git_in "$lesson_repo" switch -q lesson-branch
run_git_in "$lesson_repo" branch -q -D lessons/two
export KC_LEDGER_DIR=$complete_ledger

# Front matter that never closes does not make a lesson repo.
unclosed_repo="$work_dir/unclosed"
make_repo "$unclosed_repo" $'---\nledger: true'
check_verdict allow "allowed: a checklist whose front matter never closes" "git push -u origin lesson-branch" "$unclosed_repo"

# A session that runs an older kc-process than the installed one is refused commit, push, PR and merge
# in a ledger repo until it reloads.
config_dir="$work_dir/config"
cache_dir="$config_dir/plugins/cache/shop/kc-process"
mkdir -p "$cache_dir/1.0.0" "$cache_dir/1.1.0"
write_installs() { printf '{"plugins":{"kc-process@shop":[{"scope":"user","installPath":"%s/%s","version":"%s"}]}}\n' "$cache_dir" "$1" "$1" > "$config_dir/plugins/installed_plugins.json"; }
export CLAUDE_CONFIG_DIR="$config_dir" CLAUDE_PLUGIN_ROOT="$cache_dir/1.0.0"
write_installs 1.1.0
check_verdict deny "blocked: a stale session commits in a ledger repo" "git commit -m x"
expect_contains "the block says to reload" "/reload-plugins" "$last_hook_output"
check_verdict deny "blocked: a stale session pushes in a ledger repo" "git push -u origin lesson-branch"
expect_contains "the push block names the installed version" "older kc-process than the installed 1.1.0" "$last_hook_output"
check_verdict deny "blocked: a stale session opens a PR" "gh pr create --fill"
check_verdict deny "blocked: a stale session merges" "gh pr merge 5 --squash"
check_verdict allow "allowed: a stale session in a repo with no ledger" "git commit -m x" "$plain_repo"
write_installs 1.0.0
check_verdict allow "allowed: a current session commits in a ledger repo" "git commit -m x"
unset CLAUDE_PLUGIN_ROOT CLAUDE_CONFIG_DIR

finish

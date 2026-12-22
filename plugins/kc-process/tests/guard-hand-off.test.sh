#!/usr/bin/env bash
# Tests scripts/guard-hand-off.sh: the first push of a branch, opening a PR
# (draft or not) and handing one to review are denied unless the commit has a
# ready-receipt.sh receipt, against the stub gh in lib/
# answering from fixtures/guard-hand-off/ (PR 12 and the --head branch
# `feature` are at the reviewed commit, PR 13 is not). Each guard case
# runs twice, once with jq and once through the sed fallback.
# §H11: a clean self-correct record is needed on every push, the first and the later ones.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
# shellcheck source=lib/process-plan.sh
. "$tests_dir/lib/process-plan.sh"
require_jq
use_gh_fixtures "$tests_dir/fixtures/guard-hand-off"
export KC_READY_DIR="$work_dir/receipts"
export KC_SELF_CORRECT_DIR="$work_dir/self-correct"

reviewed=$(printf 'a%.0s' {1..40})
# Two local repos for `gh pr create` without --head: one whose HEAD has a
# receipt, one whose HEAD has none.
make_repo() {
  git init -q "$1"
  git -C "$1" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m "$2"
}
make_repo "$work_dir/ready-repo" ready
make_repo "$work_dir/draft-repo" draft
# Two repos with a hand-off checklist: one opts drafts in, one doesn't.
make_checklist_repo() {
  git init -q "$1"
  mkdir -p "$1/.claude"
  printf '%b' "$2" > "$1/.claude/hand-off-checklist.md"
  git -C "$1" add .claude
  git -C "$1" -c user.name=t -c user.email=t@example.test commit -q -m checklist
}
make_checklist_repo "$work_dir/lesson-repo" '---\ndrafts: true\n---\n\n# Hand-off checklist\n'
make_checklist_repo "$work_dir/plain-repo" '# Hand-off checklist\n\n- [ ] drafts: true is not front matter here\n'

# A bare remote holding `main` and `existing`; the work repos push to it, as
# origin, from a new branch `feature-new`. ready-repo's HEAD has a receipt,
# draft-repo's has none; offline-repo's remote can't be reached.
git init -q --bare "$work_dir/remote.git"
git -C "$work_dir/ready-repo" -c user.name=t -c user.email=t@example.test branch -m main
git -C "$work_dir/ready-repo" remote add origin "$work_dir/remote.git"
git -C "$work_dir/ready-repo" push -q origin main:main main:existing
git -C "$work_dir/ready-repo" checkout -q -b feature-new
for repo in draft-repo offline-repo; do
  [ "$repo" = draft-repo ] || make_repo "$work_dir/$repo" offline
  git -C "$work_dir/$repo" checkout -q -b feature-new
done
git -C "$work_dir/draft-repo" remote add origin "$work_dir/remote.git"
git -C "$work_dir/lesson-repo" checkout -q -b feature-new
git -C "$work_dir/lesson-repo" remote add origin "$work_dir/remote.git"
git -C "$work_dir/draft-repo" tag v1.0
git -C "$work_dir/offline-repo" remote add origin "$work_dir/missing.git"
mkdir "$work_dir/not-a-repo"
# Empty remotes: one for a repo that doesn't know the remote's default branch
# (main and master are taken as default), one that does (trunk).
git init -q --bare "$work_dir/empty.git"
git clone -q "$work_dir/empty.git" "$work_dir/fresh-repo" 2>/dev/null
git -C "$work_dir/fresh-repo" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m fresh
git -C "$work_dir/fresh-repo" checkout -q -b feature-new
git -C "$work_dir/fresh-repo" tag v2.0
git init -q --bare "$work_dir/empty-trunk.git"
git -C "$work_dir/empty-trunk.git" symbolic-ref HEAD refs/heads/trunk
git clone -q "$work_dir/empty-trunk.git" "$work_dir/trunk-repo" 2>/dev/null
git -C "$work_dir/trunk-repo" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m trunk
git -C "$work_dir/trunk-repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
git -C "$work_dir/trunk-repo" branch -q -m main
# ready-repo's HEAD is reviewed; unreviewed-side is a branch one commit past it.
git -C "$work_dir/ready-repo" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m side
git -C "$work_dir/ready-repo" branch unreviewed-side
git -C "$work_dir/ready-repo" reset -q --hard HEAD~1

# The guard reads receipts through `ready-receipt.sh check`; how a pass earns
# one is ready-receipt.test.sh's to test, so these pass receipts are written
# by hand.
mkdir -p "$KC_READY_DIR"
printf 'rounds=2\n' > "$KC_READY_DIR/$reviewed"
printf 'rounds=2\n' > "$KC_READY_DIR/$(git -C "$work_dir/ready-repo" rev-parse HEAD)"

# Wraps a shell command (no double quotes or backslashes in it) and a working
# directory in the PreToolUse stdin payload.
build_payload() {
  printf '{"session_id":"s","cwd":"%s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"%s","description":"test"},"tool_use_id":"t"}' "$2" "$1"
}

# Every repo here holds only empty commits, so they share the empty tree: its record is switched on and
# off around the pushes of a branch the remote has, which need a clean one (check_self_correct_record).
empty_tree=$(git hash-object -t tree /dev/null)
record_on() { mkdir -p "$KC_SELF_CORRECT_DIR"; printf 'tree=%s\nrounds=1\nopen=0\nclean=%s\n' "$empty_tree" "${1:-yes}" > "$KC_SELF_CORRECT_DIR/$empty_tree"; }
record_off() { rm -f "$KC_SELF_CORRECT_DIR/$empty_tree"; }

check() {
  local expectation=$1 label=$2 command=$3 cwd=${4:-$work_dir/ready-repo} mode output verdict
  for mode in jq sed; do
    if [ "$mode" = sed ]; then
      output=$(build_payload "$command" "$cwd" | KC_GUARD_NO_JQ=1 bash "$scripts/guard-hand-off.sh" 2>/dev/null)
    else
      output=$(build_payload "$command" "$cwd" | bash "$scripts/guard-hand-off.sh" 2>/dev/null)
    fi
    if [ -z "$output" ]; then
      verdict=allow
    elif grep -q '"permissionDecision":"deny"' <<< "$output"; then
      verdict=deny
    else
      verdict="unexpected output: $output"
    fi
    expect_eq "[$mode] $label" "$expectation" "$verdict"
  done
}

check deny  "blocked: gh pr ready on an unreviewed PR" \
  "gh pr ready 13"
check deny  "blocked: adding a reviewer to an unreviewed PR" \
  "gh pr edit 13 --repo acme/widgets --add-reviewer ana"
check deny  "blocked: opening a ready PR from an unreviewed HEAD" \
  "gh pr create --title 'Add widgets' --body-file /tmp/body.md" "$work_dir/draft-repo"
check deny  "blocked: cd into an unreviewed repo, then gh pr create" \
  "cd $work_dir/draft-repo && gh pr create --fill"
check deny  "blocked: reviewer request through gh api" \
  "gh api repos/acme/widgets/pulls/13/requested_reviewers -X POST -f 'reviewers[]=ana'"

# The person's approved plan decides the review pass for the branch: review 0 lets the hand-off and the
# first push through, review 1 keeps both held.
plan_transcript="$work_dir/plan-transcript.jsonl"
write_approved_plan "$work_dir/draft-repo" "$plan_transcript" . review 0
expect_hook_verdict "$scripts/guard-hand-off.sh" allow "allowed: the approved plan's review 0 opens the PR" "gh pr create --fill" "$work_dir/draft-repo" "$plan_transcript"
expect_hook_verdict "$scripts/guard-hand-off.sh" allow "allowed: the approved plan's review 0 pushes the branch" "git push -u origin feature-new" "$work_dir/draft-repo" "$plan_transcript"
expect_hook_verdict "$scripts/guard-hand-off.sh" allow "allowed: the plan read is that of the repo a cd enters" "cd $work_dir/draft-repo && gh pr create --fill" "$work_dir/not-a-repo" "$plan_transcript"
write_approved_plan "$work_dir/draft-repo" "$plan_transcript" . review 1
expect_hook_verdict "$scripts/guard-hand-off.sh" deny "blocked: the approved plan's review 1 opens nothing unreviewed" "gh pr create --fill" "$work_dir/draft-repo" "$plan_transcript"
expect_hook_verdict "$scripts/guard-hand-off.sh" deny "blocked: the approved plan's review 1 pushes nothing unreviewed" "git push -u origin feature-new" "$work_dir/draft-repo" "$plan_transcript"
rm -rf "$(git -C "$work_dir/draft-repo" rev-parse --path-format=absolute --git-path kc-shape)"
check deny  "blocked: head commit cannot be found" \
  "gh pr ready 99"

check allow "allowed: gh pr ready on a reviewed PR" \
  "gh pr ready 12 --repo acme/widgets"
check allow "allowed: current branch's PR is reviewed" \
  "gh pr edit --add-reviewer ana"
check allow "allowed: reviewer request on a reviewed PR" \
  "gh api repos/acme/widgets/pulls/12/requested_reviewers -X POST -f 'reviewers[]=ana'"
check allow "allowed: ready PR whose --head branch is reviewed" \
  "gh pr create --repo acme/widgets --head feature --fill"
check allow "allowed: ready PR whose --head branch is reviewed, repo from the directory" \
  "gh pr create --head=feature --fill"
check allow "allowed: ready PR from a reviewed HEAD" \
  "gh pr create --title 'Add widgets' --body-file /tmp/body.md"
check allow "allowed: cd into a reviewed repo, then gh pr create" \
  "cd $work_dir/ready-repo && gh pr create --fill" "$work_dir/draft-repo"
check deny  "blocked: draft PR from an unreviewed HEAD" \
  "gh pr create --draft --fill" "$work_dir/draft-repo"
check deny  "blocked: draft PR from an unreviewed HEAD, checklist without drafts front matter" \
  "gh pr create --draft --fill" "$work_dir/plain-repo"
check deny  "blocked: draft PR, short flag, checklist with drafts front matter" \
  "gh pr create -d --fill" "$work_dir/lesson-repo"
check deny  "blocked: draft PR whose --head branch has no receipt" \
  "gh pr create --draft --repo acme/widgets --head lesson --fill"
check allow "allowed: draft PR from a reviewed HEAD" \
  "gh pr create --draft --fill" "$work_dir/ready-repo"
check allow "allowed: draft PR whose --head branch is reviewed" \
  "gh pr create --draft --repo acme/widgets --head feature --fill"
check allow "allowed: back to draft" \
  "gh pr ready 13 --undo"
check deny  "blocked: --undo=false marks the PR ready" \
  "gh pr ready 13 --undo=false"
check deny  "blocked: --draft=false opens a ready PR" \
  "gh pr create --draft=false --fill" "$work_dir/draft-repo"
check deny  "blocked: --draft=true opens a draft from an unreviewed HEAD" \
  "gh pr create --draft=true --fill" "$work_dir/draft-repo"
check deny  "blocked: a draft that requests a reviewer" \
  "gh pr create --draft --reviewer ana --fill" "$work_dir/draft-repo"
check deny  "blocked: a draft that requests a reviewer, short flags" \
  "gh pr create -d -r ana --fill" "$work_dir/draft-repo"
check allow "allowed: edit without a reviewer" \
  "gh pr edit 13 --title 'Add widgets'"
check allow "allowed: user said to skip the pass" \
  "KC_READY_SKIP=1 gh pr ready 13"
check allow "allowed: reading reviewers" \
  "gh api repos/acme/widgets/pulls/13/requested_reviewers"
check allow "allowed: gh pr view" \
  "gh pr view 13 --json headRefOid"
check allow "allowed: non-gh command" \
  "git status"

# The first push of a branch.
check deny  "blocked: git push -u origin <new branch>, no receipt" \
  "git push -u origin feature-new" "$work_dir/draft-repo"
check deny  "blocked: git push origin <new branch>" \
  "git push origin feature-new" "$work_dir/draft-repo"
check deny  "blocked: git push --set-upstream origin HEAD" \
  "git push --set-upstream origin HEAD" "$work_dir/draft-repo"
check deny  "blocked: git push origin HEAD:<new branch>" \
  "git push origin HEAD:feature-new" "$work_dir/draft-repo"
check deny  "blocked: bare git push of a new current branch" \
  "git push" "$work_dir/draft-repo"
check deny  "blocked: git -C <repo> push from elsewhere" \
  "git -C $work_dir/draft-repo push -u origin feature-new" "$work_dir/not-a-repo"
check deny  "blocked: cd into the repo, then push" \
  "cd $work_dir/draft-repo && git push -u origin feature-new" "$work_dir/not-a-repo"
check allow "allowed: first push of a reviewed HEAD" \
  "git push -u origin feature-new" "$work_dir/ready-repo"
# Every push, not only the first, needs a clean self-correct record for its content.
record_off
check deny  "blocked: a later push to a branch the remote has, no self-correct record" \
  "git push origin HEAD:existing" "$work_dir/draft-repo"
check deny  "blocked: a later force push, no self-correct record" \
  "git push --force-with-lease origin existing" "$work_dir/draft-repo"
expect_contains "the block says every push needs the record" "every push needs one" "$(build_payload 'git push origin HEAD:existing' "$work_dir/draft-repo" | bash "$scripts/guard-hand-off.sh" 2>/dev/null)"
record_on no
check deny  "blocked: a later push whose record is not clean" \
  "git push origin HEAD:existing" "$work_dir/draft-repo"
record_on
check allow "allowed: a later push whose record is clean" \
  "git push origin HEAD:existing" "$work_dir/draft-repo"
record_off
check allow "allowed: a later push with the person's skip" \
  "KC_READY_SKIP=1 git push origin HEAD:existing" "$work_dir/draft-repo"
record_on
check allow "allowed: push to a branch the remote has (HEAD:existing), clean record" \
  "git push origin HEAD:existing" "$work_dir/draft-repo"
check allow "allowed: force push to a branch the remote has, clean record" \
  "git push --force-with-lease origin existing" "$work_dir/draft-repo"
check allow "allowed: push to the default branch" \
  "git push origin HEAD:main" "$work_dir/draft-repo"
check allow "allowed: push --delete" \
  "git push origin --delete feature-new" "$work_dir/draft-repo"
check allow "allowed: push :branch deletes" \
  "git push origin :feature-new" "$work_dir/draft-repo"
check allow "allowed: first push of main to an empty remote" \
  "git push -u origin main" "$work_dir/fresh-repo"
check deny  "blocked: first push of a feature branch to an empty remote" \
  "git push -u origin feature-new" "$work_dir/fresh-repo"
check allow "allowed: first push of the remote's own default branch (trunk)" \
  "git push origin trunk:trunk" "$work_dir/trunk-repo"
check deny  "blocked: main is not the default when the remote's default is trunk" \
  "git push origin main" "$work_dir/trunk-repo"
check allow "allowed: push a tag by its full ref" \
  "git push origin refs/tags/v2.0:refs/tags/v2.0" "$work_dir/fresh-repo"
check deny  "blocked: the pushed branch is checked, not HEAD" \
  "git push origin unreviewed-side:feature-x" "$work_dir/ready-repo"
check allow "allowed: git fetch is not a push" \
  "git fetch origin feature-new" "$work_dir/draft-repo"
check allow "allowed: push a tag" \
  "git push origin v1.0" "$work_dir/draft-repo"
check allow "allowed: push --tags" \
  "git push --tags" "$work_dir/draft-repo"
check allow "allowed: push outside a git repo" \
  "git push -u origin feature-new" "$work_dir/not-a-repo"
check allow "allowed: remote cannot be reached" \
  "git push -u origin feature-new" "$work_dir/offline-repo"
expect_contains "an unreachable remote is noted on stderr" "could not reach remote" \
  "$(build_payload 'git push -u origin feature-new' "$work_dir/offline-repo" | bash "$scripts/guard-hand-off.sh" 2>&1 >/dev/null)"
expect_eq "a push outside a git repo prints no note" "" \
  "$(build_payload 'git push -u origin feature-new' "$work_dir/not-a-repo" | bash "$scripts/guard-hand-off.sh" 2>&1)"
check allow "allowed: user said to skip the pass, first push" \
  "KC_READY_SKIP=1 git push -u origin feature-new" "$work_dir/draft-repo"
check allow "allowed: git commit is not a push" \
  "git commit -m 'git push later'" "$work_dir/draft-repo"

# Written from the work dir: a checklist receipt reads the checklist of the repo it runs in.
(cd "$work_dir" && bash "$scripts/ready-receipt.sh" write "$(git -C "$work_dir/lesson-repo" rev-parse HEAD)" --checklist >/dev/null)
(cd "$work_dir" && bash "$scripts/ready-receipt.sh" write "$(printf 'd%.0s' {1..40})" --checklist >/dev/null)
check deny  "blocked: a draft PR whose head has only the checklist's receipt" \
  "gh pr create --draft --fill" "$work_dir/lesson-repo"
check deny  "blocked: a draft PR from GitHub whose head has only the checklist's receipt" \
  "gh pr create --draft --repo acme/widgets --head lesson --fill"
check deny  "blocked: first push whose head has only the checklist's receipt" \
  "git push -u origin feature-new" "$work_dir/lesson-repo"
check deny  "blocked: a ready PR whose head has only the checklist's receipt" \
  "gh pr create --repo acme/widgets --head lesson --fill"

# A review receipt is not enough in a repo with a hand-off checklist (§H7): every box needs a
# verdict of PASS, or N/A with a reason.
make_checklist_repo "$work_dir/verdict-repo" '# Hand-off checklist\n\n- [ ] The shop total is documented in the README for readers.\n- [ ] Screenshots are attached to the description.\n'
git -C "$work_dir/verdict-repo" checkout -q -b feature-new
git -C "$work_dir/verdict-repo" remote add origin "$work_dir/remote.git"
verdict_head=$(git -C "$work_dir/verdict-repo" rev-parse HEAD)
printf 'rounds=2\n' > "$KC_READY_DIR/$verdict_head"
record_verdicts() {
  printf '%b' "$1" > "$work_dir/graded.md"
  (cd "$work_dir/verdict-repo" && bash "$scripts/ready-receipt.sh" write "$verdict_head" --verdicts "$work_dir/graded.md" >/dev/null 2>&1)
}
check deny  "blocked: a draft PR whose receipt has no checklist verdicts" \
  "gh pr create --draft --fill" "$work_dir/verdict-repo"
check deny  "blocked: first push whose receipt has no checklist verdicts" \
  "git push -u origin feature-new" "$work_dir/verdict-repo"
record_verdicts '- [PASS] The shop total is documented in the README for readers.\n- [FAIL] Screenshots are attached to the description.\n'
check deny  "blocked: a PR whose checklist has a FAIL box" \
  "gh pr create --fill" "$work_dir/verdict-repo"
check deny  "blocked: first push whose checklist has a FAIL box" \
  "git push -u origin feature-new" "$work_dir/verdict-repo"
check allow "allowed: user said to skip, checklist unmet" \
  "KC_READY_SKIP=1 gh pr create --fill" "$work_dir/verdict-repo"
blocked_output=$(build_payload 'gh pr create --fill' "$work_dir/verdict-repo" | bash "$scripts/guard-hand-off.sh" 2>/dev/null)
expect_contains "the block names the FAIL box" "FAIL: Screenshots are attached to the description." "$blocked_output"
expect_contains "the block gives the command to record verdicts" "ready-receipt.sh write $verdict_head --verdicts" "$blocked_output"
record_verdicts '- [PASS] The shop total is documented in the README for readers.\n'
expect_contains "the block names a box with no verdict" "no verdict: Screenshots are attached" "$(build_payload 'gh pr create --fill' "$work_dir/verdict-repo" | bash "$scripts/guard-hand-off.sh" 2>/dev/null)"
record_verdicts '- [PASS] The shop total is documented in the README for readers.\n- [N/A: no screen changed] Screenshots are attached to the description.\n'
check allow "allowed: every box PASS or N/A with a reason, PR" \
  "gh pr create --fill" "$work_dir/verdict-repo"
check allow "allowed: every box PASS or N/A with a reason, first push" \
  "git push -u origin feature-new" "$work_dir/verdict-repo"

# A small change (change-class.sh): a few prose lines alone, or the same plus a script with no risk line
# (code_small), need no pass receipt; a small change on a risk path, and a full-size change, keep the
# usual block.
prose_repo="$work_dir/prose-repo"
git init -q -b main "$prose_repo"
git init -q --bare "$work_dir/prose-remote.git"
git -C "$prose_repo" remote add origin "$work_dir/prose-remote.git"
printf 'Orders ship in one box.\nRefunds go to the card.\n' > "$prose_repo/rules.md"
git -C "$prose_repo" add rules.md
git -C "$prose_repo" -c user.name=t -c user.email=t@example.test commit -q -m rules
git -C "$prose_repo" push -q origin main
# Starts branch $1 from main and commits one added line to each file after it.
commit_branch() {
  local branch=$1 changed_file
  shift
  git -C "$prose_repo" checkout -q -b "$branch" main
  for changed_file in "$@"; do printf 'Refunds go back to the card used.\n' >> "$prose_repo/$changed_file"; done
  git -C "$prose_repo" add "$@"
  git -C "$prose_repo" -c user.name=t -c user.email=t@example.test commit -q -m "$branch"
}
commit_branch wording rules.md
# A first push asks for an approved plan (guard-hand-off-unapproved.test.sh), so these branches have one.
small_transcript="$work_dir/small-transcript.jsonl"
write_approved_plan "$prose_repo" "$small_transcript" rules.md review 1
expect_hook_verdict "$scripts/guard-hand-off.sh" allow "allowed: first push of a small prose branch, no receipt and no phrase" \
  "git push -u origin wording" "$prose_repo" "$small_transcript"
check allow "allowed: gh pr create for a small prose branch, no receipt and no phrase" \
  "gh pr create --fill" "$prose_repo"
commit_branch wording-and-tool rules.md tool.sh
write_approved_plan "$prose_repo" "$small_transcript" "rules.md tool.sh" review 1
expect_hook_verdict "$scripts/guard-hand-off.sh" allow "allowed: first push of a small code branch with no risk line, no receipt" \
  "git push -u origin wording-and-tool" "$prose_repo" "$small_transcript"
check allow "allowed: gh pr create for a small code branch with no risk line, no receipt" \
  "gh pr create --fill" "$prose_repo"
commit_branch risky auth-rules.md tool.sh
check deny  "blocked: a small change with a risk line, no receipt" \
  "git push -u origin risky" "$prose_repo"
commit_branch big rules.md a.sh b.sh c.sh d.sh e.sh
check deny  "blocked: a full-size change (six files), no receipt" \
  "git push -u origin big" "$prose_repo"
check deny  "blocked: gh pr create for a full-size change" \
  "gh pr create --fill" "$prose_repo"
commit_branch security-fix tool.sh session-timeout.sh
check deny  "blocked: a small change in a security path, no receipt" \
  "git push -u origin security-fix" "$prose_repo"
expect_contains "a risk line keeps the usual block" "KC_READY_SKIP=1" "$(build_payload 'git push -u origin risky' "$prose_repo" | bash "$scripts/guard-hand-off.sh" 2>/dev/null)"

# A small code change needs no pass receipt but still needs the hand-off checklist's verdicts.
small_checklist_repo="$work_dir/small-checklist-repo"
make_checklist_repo "$small_checklist_repo" '# Hand-off checklist\n\n- [ ] The shop total is documented in the README for readers.\n'
git -C "$small_checklist_repo" branch -q -m main
git init -q --bare "$work_dir/small-checklist-remote.git"
git -C "$small_checklist_repo" remote add origin "$work_dir/small-checklist-remote.git"
git -C "$small_checklist_repo" push -q origin main
git -C "$small_checklist_repo" checkout -q -b small-tool
printf 'echo ship\n' > "$small_checklist_repo/tool.sh"
git -C "$small_checklist_repo" add tool.sh
git -C "$small_checklist_repo" -c user.name=t -c user.email=t@example.test commit -q -m tool
check deny  "blocked: a small code branch with the checklist unmet, no receipt needed" \
  "git push -u origin small-tool" "$small_checklist_repo"
small_checklist_head=$(git -C "$small_checklist_repo" rev-parse HEAD)
printf '%b' '- [PASS] The shop total is documented in the README for readers.\n' > "$work_dir/small-graded.md"
(cd "$small_checklist_repo" && bash "$scripts/ready-receipt.sh" write "$small_checklist_head" --verdicts "$work_dir/small-graded.md" >/dev/null 2>&1)
write_approved_plan "$small_checklist_repo" "$small_transcript" tool.sh review 1
expect_hook_verdict "$scripts/guard-hand-off.sh" allow "allowed: a small code branch with every checklist box PASS, no pass receipt" \
  "git push -u origin small-tool" "$small_checklist_repo" "$small_transcript"

# A redirection on the push command is the shell's: `2>&1` is neither the remote nor a branch.
record_on
check allow "§H12 allowed: push to a branch the remote has, with 2>&1 piped to tail" \
  "git push origin HEAD:existing 2>&1 | tail -5" "$work_dir/draft-repo"
check allow "allowed: bare push of a branch the remote has, with 2>&1 (the remote is not 2>&1)" \
  "git push -u origin existing 2>&1 | tail" "$work_dir/draft-repo"
check deny  "blocked: first push of a new branch, with 2>&1 piped to tail" \
  "git push -u origin feature-new 2>&1 | tail -5" "$work_dir/draft-repo"
check deny  "blocked: first push of a new branch, output sent to a file" \
  "git push origin feature-new > push.log 2>&1" "$work_dir/draft-repo"
check allow "allowed: push to a branch the remote has, stdout and stderr to a file" \
  "git push origin HEAD:existing &> push.log" "$work_dir/draft-repo"
redirect_reason=$(build_payload 'git push -u origin feature-new 2>&1 | tail -5' "$work_dir/draft-repo" | bash "$scripts/guard-hand-off.sh" 2>/dev/null)
expect_contains "the block names the branch, not the redirection" "first push of branch 'feature-new'" "$redirect_reason"
expect_not_contains "and does not read 2>&1 as a branch" "branch '2>&1'" "$redirect_reason"

record_off
# A standing skip is given once for a branch (KC_READY_SKIP=branch, only after the user said to skip the
# pass for that branch's PRs) and honoured on its later pushes and hand-offs; other branches and other
# repositories are not skipped.
make_repo "$work_dir/skip-repo" skip
git -C "$work_dir/skip-repo" checkout -q -b feature-skip
git -C "$work_dir/skip-repo" remote add origin "$work_dir/remote.git"
make_repo "$work_dir/other-repo" other
git -C "$work_dir/other-repo" checkout -q -b feature-skip
git -C "$work_dir/other-repo" remote add origin "$work_dir/remote.git"
check deny  "§H12 blocked: before any skip, the first push of feature-skip" \
  "git push -u origin feature-skip" "$work_dir/skip-repo"
check allow "allowed: the standing skip is given on the first push" \
  "KC_READY_SKIP=branch git push -u origin feature-skip" "$work_dir/skip-repo"
check allow "allowed: a later push of the same branch needs no token" \
  "git push -u origin feature-skip" "$work_dir/skip-repo"
check allow "allowed: a later push with a redirection, no token" \
  "git push origin feature-skip 2>&1 | tail" "$work_dir/skip-repo"
check allow "allowed: opening the PR of the skipped branch needs no token" \
  "gh pr create --fill" "$work_dir/skip-repo"
check deny  "blocked: another branch of the same repository is not skipped" \
  "git push origin HEAD:feature-other" "$work_dir/skip-repo"
check deny  "blocked: the same branch name in another repository is not skipped" \
  "git push -u origin feature-skip" "$work_dir/other-repo"
check deny  "blocked: a hand-off of a PR whose branch has no skip" \
  "gh pr ready 13"
check allow "allowed: the standing skip is given on a hand-off of a PR (branch from gh)" \
  "KC_READY_SKIP=branch gh pr ready 13"
check allow "allowed: a later hand-off of that PR needs no token" \
  "gh pr ready 13"

# Content, not a commit (kc-process:self-correct's tree-keyed record): the block names what is missing, and a
# receipt kept for a tree answers for another commit of the same content.
tree_repo="$work_dir/tree-repo"
make_repo "$tree_repo" first
git -C "$tree_repo" checkout -q -b feature-tree
tree_head=$(git -C "$tree_repo" rev-parse HEAD)
tree_hash=$(git -C "$tree_repo" rev-parse 'HEAD^{tree}')
tree_block() { build_payload 'gh pr create --fill' "$tree_repo" | bash "$scripts/guard-hand-off.sh" 2>/dev/null; }
expect_contains "no record for the content: the block says to run kc-process:self-correct" "/kc-process:self-correct" "$(tree_block)"
expect_contains "and names the tree" "$tree_hash" "$(tree_block)"
mkdir -p "$KC_SELF_CORRECT_DIR"
printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$tree_hash" > "$KC_SELF_CORRECT_DIR/$tree_hash"
expect_contains "a record but no receipt: the block says to run kc-process:ready-for-human-review" "/kc-process:ready-for-human-review: it confirms the self-correct record matches" "$(tree_block)"
expect_not_contains "and no longer asks for kc-process:self-correct" "run /kc-process:self-correct" "$(tree_block)"
printf 'sha=%s\nrounds=1\nopen=0\nclean=yes\ntree=%s\n' "$(printf 'f%.0s' {1..40})" "$tree_hash" > "$KC_READY_DIR/tree-$tree_hash"
check allow "allowed: a commit with no receipt of its own whose content has one (an amend, a rebase)" \
  "gh pr create --fill" "$tree_repo"
git -C "$tree_repo" -c user.name=t -c user.email=t@example.test commit -q --allow-empty --amend -m "first, reworded"
expect_eq "the amend is another commit" different "$([ "$(git -C "$tree_repo" rev-parse HEAD)" != "$tree_head" ] && echo different || echo same)"
check allow "allowed: the amended commit, same tree" \
  "gh pr create --fill" "$tree_repo"
printf 'changed\n' > "$tree_repo/new.txt"
git -C "$tree_repo" add new.txt
git -C "$tree_repo" -c user.name=t -c user.email=t@example.test commit -q -m "changed content"
check deny  "blocked: changed content has neither a receipt nor a kept one" \
  "gh pr create --fill" "$tree_repo"


finish

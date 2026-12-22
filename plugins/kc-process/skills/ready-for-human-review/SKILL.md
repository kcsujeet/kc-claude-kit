---
name: ready-for-human-review
description: "Is this change ready for a human reviewer? Confirms the self-correct record matches the content, grades the hand-off and PR body, writes the receipt. Use on \"ready for review\", a guard block, or \"is it ready?\" / \"can I mark it ready?\" (reads the checks, reports what is missing, runs nothing)."
---

# Ready for human review

Answers one question: is this change ready for a human reviewer? It does not review the code (`kc-process:self-correct` does, and records the content it reviewed); it confirms that record matches the content being handed over, grades the hand-off and writes the receipt `guard-hand-off.sh` and `guard-merge.sh` check. A PR merges only on a clean receipt. Full wording of each step: `${CLAUDE_PLUGIN_ROOT}/skills/ready-for-human-review/references/detail.md` (read the matching `### ` section of each line that applies before acting; a file under ~200 lines, read whole).

- A question ("is it ready?", "can I mark it ready?") is answered by reading the record, the checklist and the receipt: say what is missing, run nothing, write no receipt.

## Size

1. `change-class.sh` classes the change `prose_small` or `code_small` (`pass-size.sh` small, no `risk:` line): no record, no receipt.

## Confirm the review

1. Hash the content being handed over: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" tree-hash.sh HEAD`.
2. `bash "${CLAUDE_PLUGIN_ROOT}/scripts/self-correct-record.sh" check <tree>` prints the record: open, size, pass folder. No record, or an unclean one: run `kc-process:self-correct` on the content (on the delta, when it changed since a record), then come back.
3. Open findings in the record go to the person with the fix, as decisions.

## Hand-off

1. Load `kc-handbook:write-for-humans`, then write the PR title (first line), a blank line and the body to `kc-pr/<branch>.md` in the git folder (`git rev-parse --git-path kc-pr/<branch>.md`), or, when that folder may not be written, to a file outside the checkout passed to `ship.sh --text`, following its steps. This, the grading, the risk section and CI's commands come before `ship.sh`, which asks for them.
2. Grade each box of `.claude/hand-off-checklist.md` against the PR as it will be read (body file, ticket, paired PRs). Save `checklist.md` in the pass folder: the boxes with `[PASS]`, `[FAIL]` or `[N/A: reason]`. No such file: check against the repo's PR template and say so. A FAIL is fixed or goes to the person.
3. Add a **Risk** section to the description: Impact (from the `risk:` lines), Rollback (two-way or one-way door), Detection (how a failure shows). High impact with a one-way door, or a failure nothing reports, goes to the person with the fix.
4. Run CI's commands locally, each through `run-once.sh bash -c '<command>'` (`.claude/ci-commands`, else the test command plus lint and typecheck), so a pass on this content is not run again; fix a failure like a finding, through `kc-process:self-correct`.
5. When the change shows people something (a rendered UI file changed), record a walkthrough video, on the committed version and before the pull request opens, and attach it, with the screenshots, to the PR description (§H9). Never ask whether to. Skip it only when the person already said no to a video: put their words, word for word, in the receipt (`--no-video`), not in the PR body; with no finished review, their typed "approve no video" and `KC_NO_VIDEO=1` on the command.

## Receipt

1. Write the receipt, from the repo root. It checks only that the pushed content has a self-correct record, that nothing is open and, in a public repo, that the diff names no private client term: the round close (`self-correct-record.sh write`) already checked the pass folder.

```bash
bash "${CLAUDE_PLUGIN_ROOT}/scripts/ready-receipt.sh" write <full-sha> --verdicts <pass-folder>/checklist.md [--task <ticket key>] [--no-video "<their words>"]
```

2. Open the PR from the body file (`--title` its first line, `--body-file` the rest); check `gh pr view --json headRefOid` is the commit. A stuck PR head: `gh api -X PATCH repos/<owner>/<repo>/pulls/<n> -f base=<base>`. Retry a server-side push error once.
3. Never write a record yourself to get past the receipt; run what is missing.
4. Content changed since the receipt (a fix, a reviewer's change): `kc-process:self-correct` on the delta, then `ready-receipt.sh write <new-sha>`. `--after <receipt-sha>` only keeps the PR in review: it needs a clean record for the pushed content, and grades the checklist and body only with `--body-changed --verdicts <file>`. Answer every PR comment, bot reviewers included.
5. The person says skip: prefix the command with `KC_READY_SKIP=1`. When they say to skip it for all of a branch's PRs, `KC_READY_SKIP=branch` once: `branch-skip.sh` records it and the branch's later pushes and hand-offs pass with no token. Never on your own.
6. A guard still needs the person's words: `approvals-needed.sh` lists them; ask in one message.

## After the reviewer comments

1. Queue each comment (`feedback-queue.sh add`) and answer the batch with `feedback-queue.sh settle`.
2. Sort each comment: covered (a rule said it: fix the check that missed it), new (a lesson with a box), disagreement (settled once into `.claude/review-conventions.md`).
3. Check a requested change like your own before writing it.
4. Record the round: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" review-tally.sh add <pr-url> <covered> <new> <disagreement>`; `review-tally.sh report` totals per month; `review-tally.sh reverts <repo-dir> [<since>]` lists reverts.

## Report

```
### Ready for human review: <PR title>
**Head:** `<short-sha>` · **Content:** `<short tree hash>` · **Size:** <small|full> · **Rounds:** <k> · **Open:** <n>
**Risk:** <impact> · <two-way|one-way door> · <how a failure shows>

| Check | Result |
|-------|--------|
| Self-correct record | clean, for this content |
| Hand-off checklist | <n> PASS · <n> N/A · <n> FAIL |
| CI's commands | <which ran, passing or not> |
| Receipt | <written | refused: why> |
```

## Checklist

- [ ] Tick each box, then say PASS, FAIL (file:line) or N/A (why). Detail per box: `references/detail.md`.

- [ ] §H11 A `kc-process:self-correct` record matches the content handed over (tree hash) on every push; the receipt names it. Held by `ready-receipt.sh`, `guard-hand-off.sh`. (N/A: a small change needing no receipt)
- [ ] §H5 Changes since the receipt ran `kc-process:self-correct` on the delta; a reviewer's change was checked like yours; every PR comment has a reply (`ready-receipt.sh`). (N/A: nothing changed since the receipt)
- [ ] §H7 Every hand-off box has a verdict (`--verdicts`); no hand-off action ran while one was FAIL or unrecorded. Held by `guard-hand-off.sh`, `guard-tracker-transition.sh`. (N/A: no hand-off checklist)
- [ ] §H12 A user's skip is recorded once per branch (`KC_READY_SKIP=branch`) and honoured on later pushes; a push's redirections (`2>&1`) are not read as a remote or branch. Held by `guard-hand-off.sh`. (N/A: no skip)
- [ ] §H13 A push after a review comment needs a clean record for its content and a reply on every comment; the checklist and body are graded only when they changed. Held by `ready-receipt.sh`. (N/A: first hand-off)
- [ ] §H10 The PR description is short: what changed and why, how to test, evidence; no process notes or word counts; `check-pr-body.sh check <file>` passes (the hook runs it on `gh pr create`/`edit`). (N/A: never)
- [ ] §H9 Screenshots and a walkthrough video are attached to the PR (`gh pr edit <n> --attach`); no video only on the person's recorded no. `check-pr-body.sh`. (N/A: no rendered UI file changed)

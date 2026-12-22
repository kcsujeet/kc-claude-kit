---
name: self-correct
description: "Review and QA your own change, committed or not, and fix every finding until clean; records the content reviewed. Use on \"self-review\", \"fix what the review finds\"."
---

# Self-correct

Reviews your own change once with `kc-reviewer:code-review` (skeptic, reviewers, then QA), settles every finding, and records the content, committed or not. The record is keyed on the git tree hash, so a later commit of the same content matches it. Wording of each step: `${CLAUDE_PLUGIN_ROOT}/skills/self-correct/references/detail.md` (read the detail of each step and box that applies before acting).

## Before the review

1. `git fetch origin`, then gather the working tree against the base: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" gather-review.sh --worktree origin/<base> --out-dir <pass>/round-1`. The pass folder is outside any checkout (`${TMPDIR:-/tmp}/kc-pass-<tree>`).
2. Size it with `pass-size.sh <dir>/review.diff <dir>/changed-files.txt` (same wrapper). Follow `MUTATION=`; copy `SIZE=` and its `risk:` lines into the report and the record.
3. Pick the test command for the changed files. When `MUTATION=run`, start `surviving-mutants.sh` with it; its output goes to the `rules` reviewer.

## The review

1. Run `kc-reviewer:code-review` on the whole diff: the skeptic, apply what it reports, gather again, then the reviewers.
2. A finding that changes the shape of the change (§G5) is the person's call. Record each finding's unit with `note-finding.sh` from `kc-engineer:shape-the-change`.
3. Write the fixes yourself. Sort first: fix only what lets something wrong through.
4. Prove dead code dead (every input state: null, undefined, empty, zero) before removing it. Fix a duplication finding by consolidating to one copy.
5. Before each fix run `trace-uses.sh --symbols <names>` and judge every use. Add a test per behaviour-changing fix; see it fail with the old line back.
6. Record every finding and every file edited after the review in `<pass>/fixes.txt`, one line each: `fixed`, `mechanical`, `dismissed`, `moved`, `asked` or `open`. A finding is named by the number `self-correct-record.sh findings --pass <pass>` prints; an edit no finding asked for starts with `new` (§SC3).
7. Ask about a finding, never to skip a step. Only a product, scope or irreversible call is the person's.
8. Run typecheck, lint, each fix's test and its uses' tests; the full suite once, at the end, through `run-once.sh`.

## Record, then QA

1. `bash "${CLAUDE_PLUGIN_ROOT}/scripts/self-correct-record.sh" write --open <n> --size <small|full> --pass <pass>`. It refuses an unsettled finding, an unnamed edit and a review that is due.
2. With a clean record, run `kc-reviewer:code-review` Step 5 (QA), each changed behaviour with `kc-qa:test-the-change`. A QA finding is fixed, added to `fixes.txt`, and the record written again.
3. Name each finding the close prints as dropped or moved when asking for the merge.

## Later changes

1. Comments, QA and feedback get no new review: fix, list in `fixes.txt`, run their tests, write the record again. Read every waiting comment first.
2. `bash "${CLAUDE_PLUGIN_ROOT}/scripts/next-review.sh" --pass <pass>` decides the exceptions. `REVIEW=bugs`: one bug reviewer on the change since `since:`. `REVIEW=full`: one review on it. Never judge this yourself.
3. For either, gather with `--since-tree <since>` into the next `round-<k>`; `bugs` closes with `check-review-round.sh --bugs`.
4. When a screen changed, test only its `qa-item:` lines.

## Feedback during an open review

- While `review-lock.sh status <round-dir>` prints the lock, note feedback and build nothing. A running review never restarts.
- When `report-locked-change.sh` says files changed: stop, run `review-lock.sh set-aside <round-dir>`, close the round, apply the saved patch, and tell the person what changed.

## Report

```
### Self-correct: <change title>
**Content:** `<short tree hash>` · **Size:** <small|full> · **Not fixed:** <n>
- Review: <n> found · <n> fixed · <n> dropped · <n> moved
- QA: <what was tested>
- Proof: <n> tests, each failed with its fix broken · lint · types

**Not fixed:**
- `<file>:L<n>` <finding>. <Dropped: why | Moved: ticket or pull request>.
```

## Checklist

- [ ] Tick each box, then say PASS, FAIL (file:line) or N/A (why). Detail per box: `references/detail.md`.

- [ ] §SC1 One review of the whole change; another only where `next-review.sh` prints `bugs` or `full`. Held by `self-correct-record.sh`. (N/A: never)
- [ ] §SC2 One writer: every fix was written by you from the finding; no reviewer's edit applied unread. (N/A: no findings)
- [ ] §SC3 Every finding was settled before the record: fixed, dropped with its reason, moved to named work, or asked when you could not; no skip asked for. Held by `self-correct-record.sh`. (N/A: none found)
- [ ] §SC4 Each behaviour fix has a test that fails without it; dead code was run through every input state its type admits (null, undefined, empty) first; duplication fixed by consolidating to one copy. (N/A: no fixes)
- [ ] §SC5 The record names the content reviewed (its tree hash), not a commit. Held by `self-correct-record.sh`. (N/A: never)
- [ ] §SC6 Each file edited after the review is named by a `fixed` or `mechanical` line of `fixes.txt` (a base merge is no edit). Held by `self-correct-record.sh`. (N/A: no later edit)

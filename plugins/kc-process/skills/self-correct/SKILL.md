---
name: self-correct
description: "Review and QA your own change, committed or not, and fix every finding until clean; records the content reviewed. Use on \"self-review\", \"fix what the review finds\"."
---

# Self-correct

Reviews your own change with `kc-reviewer:code-review` (its skeptic, its topics, then its QA walk) and fixes every finding, code review and QA alike, until clean. The change may be committed or still in the working tree. The reviewer after it should find nothing the project's rules already say. Round 1 reviews the whole change; round 2 runs only when round 1's fixes changed non-test code, on those fixes and every use of what they changed, for the topics they touch (a later push reviews only what is new and has no round 2, see "A later push"); there is no round 3, and every finding left is settled before the record closes. The record it writes is keyed on the content it reviewed (its git tree hash), so a later commit of the same content matches it. Full wording of each step: `${CLAUDE_PLUGIN_ROOT}/skills/self-correct/references/detail.md` (read the detail of each step and box that applies before acting; a file under ~200 lines, read whole).

## Before round 1

1. `git fetch origin`, then gather the working tree against the base, untracked files included: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" gather-review.sh --worktree origin/<base> --out-dir <pass>/round-1`. Never a local base. A `BASE_STALE=` line means gather again against the ref it names.
2. Size it: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" pass-size.sh <dir>/review.diff <dir>/changed-files.txt`. Follow `MUTATION=`; copy `SIZE=`, its reasons and its `risk:` lines into the report and the record (`--size`). Never override them.
3. The pass folder lives outside any checkout (`${TMPDIR:-/tmp}/kc-pass-<tree>`). Do not rebase or reset while rounds run.
4. Pick the test command: the specs covering the changed files, narrowed to seconds, plus the install command when a fresh checkout needs one.
5. When `MUTATION=run`, start `surviving-mutants.sh` on the whole diff (one run per area) with that command; give its output to the testing topic.

## Round 1

1. Run `kc-reviewer:code-review` on the whole diff, its skeptic first: fix the skeptic's `delete` and `reuse` findings, gather round 1 again, then dispatch the topics on what is left, with fixes and mutation output as optional inputs (its Step 3). Save the skeptic's block to `round-1/skeptic.txt`, every topic block verbatim to `round-1/verdicts/<topic>.txt` and your `SCOPE:` block to `verdicts/scope.txt`. `verify-topic-blocks.sh <pass>/round-1 <repo>` is the verification record: save it to `verdicts/verification.txt`.
2. A finding that changes the shape of the change (§G5, simplicity §P16) is the person's call; if taken, drop other edits and run round 1 once more on the new code. Record each finding's unit with `note-finding.sh` from `kc-engineer:shape-the-change`: a second finding for one unit reopens the shape.
3. Write one line per kind of mistake the findings show (a do or don't); check every fix against it.
4. Write the fixes yourself. Sort first: fix only what lets something wrong through; a `(fails safe)` or pre-existing finding is dropped with its reason or moved to a named ticket or pull request. QA findings are fixed like code-review findings.
5. Prove dead code dead (every input state: null, undefined, empty, zero) before removing it.
6. Fix a duplication finding by consolidating to one copy.
7. Apply a topic's edits only if `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" check-topic-fixes.sh <pass>/round-1/verdicts` prints `apply`; each `write` is yours to write from its `FIX:` line.
8. Before each fix run `trace-uses.sh --symbols <names>` and give every use a verdict (breaks, changes, fine).
9. Add a test per behaviour-changing fix; put the old line back, see it fail, restore.
10. Record every finding in `<pass>/fixes.txt`: `fixed<TAB>finding<TAB>test file`, `mechanical<TAB>finding`, `dismissed<TAB>finding<TAB>reason` (a rule or convention, `fails safe: <why>`, `pre-existing: <the check on the base>` or `not so: <what you read>`, never the plan), `moved<TAB>finding<TAB>ticket or pull request`, `asked<TAB>finding<TAB>the person's words`, or, while waiting, `open<TAB>finding<TAB>checked: <what you read>; pick: <your answer>`. `self-correct-record.sh write` checks each line and won't close while one is unsettled (§SC3).
11. Ask about a finding, never to skip or allow a step: a refusing guard means a finding is unsettled. Ask the person only a product, scope or irreversible call, worded as `Product:`, `Scope:`, `Irreversible:` or `Intent:` (`guard-ask-product-only.sh`); keep a wider-fix approval word for word in the report. Settle code-style conflicts yourself and record them in `.claude/review-conventions.md`.
12. Run typecheck, lint, each fix's test and its uses' tests (the full suite once, at the end: `run-once.sh`). The fixes stay in the working tree: this skill commits nothing.

## Round 2

1. Only when round 1's fixes changed non-test code: `gather-review.sh --worktree origin/<base> --since-tree <round 1's TREE> --out-dir <pass>/round-2`, then `kc-reviewer:code-review` on that delta with `select-topics.sh --later-round`, so only the topics the fixes touch run. Fixes that changed only tests, or nothing, end at round 1.
2. `verify-topic-blocks.sh --later-round <pass>/round-2 <repo>` is the verification record: save it to `verdicts/verification.txt`; put `<n> fixes re-checked`, `<n> rewrites checked`, `<n> rename-only lines kept` in `verdicts/checklist.txt`.
3. Save `trace-uses.sh` output as `uses.txt`, a verdict per use in `uses-verdicts.txt` (`<use line><TAB><fine|breaks|changes><TAB><why>`), each read, never stamped by script; run those tests; fix as in round 1.
4. Round 2 is the last round, and no fix is reviewed again after it. What it still finds is fixed, dismissed, moved or asked: settle each in `final.txt` (`fixed<TAB>finding<TAB>file`, one line per file changed; the rest as in `fixes.txt`), then tell the person the approach. When the person limits the rounds ("stop at 1"), or the branch's approved plan does (`process-plan.sh value review` prints 1; its `walk` says whether the QA walk runs), write the record with `--rounds-limited "<their words>"`, the plan's approved line when it set the limit. When round 1's fixes edit a non-test file outside round 1's change, or add a kind of risk, show the person and write the record with `--scope-approved "<their words>"`.
5. Judge round 2 with an agent other than the one that wrote its fixes: `fixes.txt` carries `writer<TAB><round><TAB><id>` and each verdict file `REVIEWER: <id>`; `self-correct-record.sh` refuses the same id.

## A later push

- The first push of a branch gets up to two rounds and the QA walk. Any later push (the branch is already on its remote, or a PR exists) gets one round on what is new, and a walk of only the screens it changed. Read every waiting comment first, then fix, review and push them together:

1. Round 1 runs as above, skeptic first and every topic the new part touches, on what is new since the last reviewed push: `self-correct-record.sh reviewed-push origin/<base>` prints that content, passed on as `gather-review.sh --worktree origin/<base> --since-tree <it>` (nothing printed: gather the whole change), and `trace-uses.sh` lists the code that uses it. Its blocks are regraded by their own reviewer when malformed, never by a new round 1.
2. You check your own round-1 fixes: `trace-uses.sh` on them saved as `round-1/uses.txt` with a verdict per use in `round-1/uses-verdicts.txt` (as round 2's), and a failing-first test per fix, each a `fixed` line of `fixes.txt` naming that test file. No second agent round.
3. Settle what round 1 found in `final.txt`. `self-correct-record.sh write --rounds 1` accepts content changed after round 1 on that, with no `--rounds-limited` words, when the current branch is on its remote (`git ls-remote`).
4. While fixing, run only the tests of the code you touched. Run the full tests once, at the end, through `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-once.sh" <command>`, which skips a run that already passed on the same content.
5. When the fix changed a screen (`WALK=required` on round 1's diff), walk only its `walk-item:` lines, on the screens kc-reviewer's `list-screens.sh` prints for that diff, after the record is clean.
6. Merging the base into the branch is not an edit: only the branch's own changes since the round count.

## Feedback during an open round

- Feedback that arrives while a review round is open (`review-lock.sh status <round-dir>` prints the lock) is noted, not built: `guard-review-walk.sh` refuses repo edits in that worktree from any session, the REPL tool's `write(` and `edit(` included; another worktree is never held. A running review never restarts.
- A note says the files changed while the round is open (`report-locked-change.sh`): stop, run `review-lock.sh set-aside <round-dir>`, close the round, then apply the patch it saved. The order is always: blocks saved, checks passed, lock gone, then the first fix.
- After the round ends, build all of it. It is checked once, in the next round the plan allows (`process-plan.sh rounds`). With no round left, check it yourself as for a later push: `trace-uses.sh`, a failing-first test per fix, each a `fixed` line in `final.txt`, no new review round.
- When a round's close says its result is void (files changed that no guard saw written), tell the person how each file changed before going on.

## Record

1. `bash "${CLAUDE_PLUGIN_ROOT}/scripts/self-correct-record.sh" write --rounds <1-2> --open <n> --size <small|full> --pass <pass>`. This is the round close: every check of the pass folder runs here once (fixes.txt included), and the push receipt only asks whether a clean record names the pushed content. It keys the record on the working tree's content and refuses when the content changed after the last round, except after the last round: every file changed since must be named by a `final.txt` `fixed` line.
2. With a clean record on a first push, `kc-reviewer:code-review` Step 5 walks the finished change once (QA), each changed behaviour with `kc-qa:ui`, `kc-qa:ux` and `kc-qa:e2e`; a walk finding is fixed and settled in `final.txt`, a product call goes to the person first.
3. Content changed since the record (a fix, a reviewer's change, a squash that alters it): run this skill again on the delta, as a later round.
4. Show the person, with the diff, each finding the close prints as dropped or moved, with its reason.

## Report

```
### Self-correct: <change title>
**Content:** `<short tree hash>` · **Size:** <small|full> · **Rounds:** <k> · **Not fixed:** <n>

| Check | Round 1 | Fixes |
|-------|---------|-------|
| Code review | <n> found · <n> fails safe · <n> asked | <n> mechanical · <n> written · <n> dropped · <n> moved |
| Skeptic | <n> units · <n> findings | <n> deleted · <n> reused |
| QA walk | <what was walked, after the record> | <walk fixes in final.txt> |
| Proof | — | <n> tests, each failed with its fix broken · lint · types |
| Lessons | <n> kinds | <n> fixes rewritten |
| Mutation | <n> mutants · <n> survived, or "no new branch" | — |

**Not fixed:**
- `<file>:L<n>` <finding>. <Dropped: why | Moved: ticket or pull request>.
```

## Checklist

- [ ] Tick each box, then say PASS, FAIL (file:line) or N/A (why). Detail per box: `references/detail.md`.

- [ ] §SC1 Rounds converge: round 1 whole diff; round 2 only when fixes changed non-test code, on the fixes and their uses; at most 2; every finding of the last is settled. Held by `self-correct-record.sh`. (N/A: never)
- [ ] §SC2 One writer: only mechanical edits (`check-topic-fixes.sh` `apply`) applied as written; every `write` was written by you. (N/A: no topic edits)
- [ ] §SC3 Every finding was settled before the record: fixed, dropped with its reason, moved to named work, or asked when you could not; no skip asked for. Held by `self-correct-record.sh`. (N/A: none found)
- [ ] §SC4 Each behaviour fix has a test that fails when it is broken; dead code was run through every input state (null, undefined, empty) first; duplication fixed by consolidating to one copy. (N/A: no fixes)
- [ ] §SC5 The record names the content reviewed (the tree hash), not a commit, and the last round read that content. Held by `self-correct-record.sh`. (N/A: never)
- [ ] §SC6 After the last round no round runs: each file the branch itself changed since (a base merge is no edit) is in by a `final.txt` `fixed` line. Held by `self-correct-record.sh`. (N/A: last round found nothing)
- [ ] §SC7 A later round was judged by an agent other than the one that wrote its fixes, and a limit on rounds is recorded with the person's words. Held by `self-correct-record.sh`. (N/A: one round)
- [ ] §SC9 A later push had one round on what is new (`reviewed-push`), a walk of only the changed screens, `uses.txt` verdicts a `fixed` line naming a failing-first test (`self-correct-record.sh`). (N/A: first push)
- [ ] §SC8 Each use a later round lists was read; its verdict says why in 3+ words (what was read and found), never one reason stamped on all. Held by `self-correct-record.sh`. (N/A: one round)

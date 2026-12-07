---
name: self-correct
description: "Review and QA your own change, committed or not, and fix every finding until clean; records the content reviewed. Use on \"self-review\", \"fix what the review finds\"."
---

# Self-correct

Reviews your own change with `kc-reviewer:code-review` (its topics and its QA walk) and fixes every finding, code review and QA alike, in rounds until clean. The change may be committed or still in the working tree. The reviewer after it should find nothing the project's rules already say. Round 1 reviews the whole change, each later round only the fixes since the round before plus every use of what they changed, each round's fixes smaller than the last, at most three rounds; what is left goes to the person as decisions. The record it writes is keyed on the content it reviewed (its git tree hash), so a later commit of the same content matches it. Full wording of each step: `${CLAUDE_PLUGIN_ROOT}/skills/self-correct/references/detail.md` (read the matching `### ` section when a line here is unclear).

## Before round 1

1. `git fetch origin`, then gather the working tree against the base, untracked files included: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" gather-review.sh --worktree origin/<base> --out-dir <pass>/round-1`. Never a local base. A `BASE_STALE=` line means gather again against the ref it names.
2. Size it: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" pass-size.sh <dir>/review.diff <dir>/changed-files.txt`. Follow `MUTATION=`; copy `SIZE=`, its reasons and its `risk:` lines into the report and the record (`--size`). Never override them.
3. The pass folder lives outside any checkout (`${TMPDIR:-/tmp}/kc-pass-<tree>`). Do not rebase or reset while rounds run.
4. Pick the test command: the specs covering the changed files, narrowed to seconds, plus the install command when a fresh checkout needs one.
5. When `MUTATION=run`, start `surviving-mutants.sh` on the whole diff (one run per area) with that command; give its output to the testing topic.

## Round 1

1. Run `kc-reviewer:code-review` on the whole diff: its topics and its QA walk (every changed behaviour, no separate QA), with fixes and mutation output as optional inputs (its Step 3). Walk each changed behaviour with `kc-qa:ui`, `kc-qa:ux` and `kc-qa:e2e`. Save every block verbatim to `round-1/verdicts/<topic>.txt` (`review-mode.sh` only picks one reviewer dispatch or one per topic; the record notes the mode) and your `SCOPE:` block to `verdicts/scope.txt`. `verify-topic-blocks.sh <pass>/round-1 <repo>` is the verification record: save it to `verdicts/verification.txt`.
2. A finding that changes the shape of the change (§G5, simplicity §P16) is the person's call; if taken, drop other edits and run round 1 once more on the new code. Record each finding's unit with `note-finding.sh` from `kc-engineer:shape-the-change`: a second finding for one unit reopens the shape.
3. Write one line per kind of mistake the findings show (a do or don't); check every fix against it.
4. Write the fixes yourself. Sort first: fix only what lets something wrong through; `(fails safe)` and pre-existing findings go on the open list with a reason. QA findings are fixed like code-review findings.
5. Prove dead code dead (every input state: null, undefined, empty, zero) before removing it.
6. Fix a duplication finding by consolidating to one copy.
7. Apply a topic's edits only if `bash "${CLAUDE_PLUGIN_ROOT}/scripts/run-reviewer-script.sh" check-topic-fixes.sh <pass>/round-1/verdicts` prints `apply`; each `write` is yours to write from its `FIX:` line.
8. Before each fix run `trace-uses.sh --symbols <names>` and give every use a verdict (breaks, changes, fine).
9. Add a test per behaviour-changing fix; put the old line back, see it fail, restore.
10. Record every finding in `<pass>/fixes.txt`: `fixed<TAB>finding<TAB>test file`, `mechanical<TAB>finding`, or `open<TAB>finding<TAB>fails safe | needs a decision | pre-existing`.
11. Ask the person only a product, scope or irreversible call, worded as `Product:`, `Scope:`, `Irreversible:` or `Intent:` (`guard-ask-product-only.sh`); keep a wider-fix approval word for word (`--scope-approved`). Settle code-style conflicts yourself and record them in `.claude/review-conventions.md`.
12. Run typecheck, lint, each fix's test and its uses' tests. The fixes stay in the working tree: this skill commits nothing.

## Later rounds

1. `gather-review.sh --worktree origin/<base> --since-tree <previous round's TREE> --out-dir <pass>/round-<k>`, then `kc-reviewer:code-review` on that delta with `select-topics.sh --later-round`, walking again (`kc-qa:ui`, `kc-qa:ux`, `kc-qa:e2e`) what the fixes touched.
2. `verify-topic-blocks.sh --later-round <pass>/round-<k> <repo>` is the verification record: save it to `verdicts/verification.txt`; put `<n> fixes re-checked`, `<n> rewrites checked`, `<n> rename-only lines kept` and a `Walk:` line per walk-item in `verdicts/checklist.txt`.
3. Save `trace-uses.sh` output as `uses.txt`, a verdict per use in `uses-verdicts.txt` (`<use line><TAB><fine|breaks|changes><TAB><why>`), each read, never stamped by script; run those tests; fix as in round 1.
4. Round 3 is the last review round, and no fix is reviewed again after it. What it still finds is fixed, dismissed or asked: settle each in `final.txt` (`fixed<TAB>finding<TAB>file`, one line per file changed; `dismissed`; or `asked` with the person's words), then tell the person the approach. When the person limits the rounds ("stop at 2"), write the record with `--rounds-limited "<their words>"`.
5. Judge each later round with an agent other than the one that wrote its fixes: `fixes.txt` carries `writer<TAB><round><TAB><id>` and each verdict file `REVIEWER: <id>`; `self-correct-record.sh` refuses the same id.

## Record

1. `bash "${CLAUDE_PLUGIN_ROOT}/scripts/self-correct-record.sh" write --rounds <1-3> --open <n> --size <small|full> --pass <pass>`. It keys the record on the working tree's content and refuses when the content changed after the last round, except after round 3: every file changed since round 3 must be named by a `final.txt` `fixed` line.
2. Content changed since the record (a fix, a reviewer's change, a squash that alters it): run this skill again on the delta, as a later round.
3. Leftovers go to the person: each open finding with its reason and a one-line fix.

## Report

```
### Self-correct: <change title>
**Content:** `<short tree hash>` · **Size:** <small|full> · **Rounds:** <k> · **Open:** <n>

| Check | Round 1 | Fixes |
|-------|---------|-------|
| Code review | <n> found · <n> fails safe · <n> asked | <n> mechanical · <n> written · <n> open |
| QA walk | <what was walked> | <what the fixes changed> |
| Proof | — | <n> tests, each failed with its fix broken · lint · types |
| Lessons | <n> kinds | <n> fixes rewritten |
| Mutation | <n> mutants · <n> survived, or "no new branch" | — |

**Open (your call):**
- `<file>:L<n>` <finding> (<fails safe | needs a decision | pre-existing>). Fix: <one line>.
```

## Checklist

- [ ] Tick each box, then say PASS, FAIL (file:line) or N/A (why). Detail per box: `references/detail.md`.

- [ ] §SC1 Rounds converge: round 1 whole diff, later rounds the fixes and their uses, each smaller, at most 3, last found nothing or an open list. Held by `self-correct-record.sh`, `ready-receipt.sh`. (N/A: never)
- [ ] §SC2 One writer: only mechanical edits (`check-topic-fixes.sh` `apply`) applied as written; every `write` was written by you. (N/A: no topic edits)
- [ ] §SC3 Only what lets something wrong through was fixed, QA findings included; the rest is an `open` line with its reason; "pre-existing" names the check run on the base. (N/A: round 1 found nothing)
- [ ] §SC4 Each behaviour fix has a test that fails when it is broken; dead code was run through every input state (null, undefined, empty) first; duplication fixed by consolidating to one copy. (N/A: no fixes)
- [ ] §SC5 The record names the content reviewed (the tree hash), not a commit, and the last round read that content. Held by `self-correct-record.sh`. (N/A: never)
- [ ] §SC6 After round 3 no round runs: each file changed since it is named by a `final.txt` `fixed` line. Held by `self-correct-record.sh`. (N/A: round 3 found nothing)
- [ ] §SC7 A later round was judged by an agent other than the one that wrote its fixes, and a limit on rounds is recorded with the person's words. Held by `self-correct-record.sh`. (N/A: one round)
- [ ] §SC8 Each use a later round lists was read and its verdict says why in three or more words (what was read, what was found); a verdict written to every line by a script is no verdict. Held by `ready-receipt.sh`. (N/A: one round)

---
name: look-back
description: Use when a task is handed off (your pull request merged or with its reviewer, or a review you did closed): list all feedback from the record, give each a verdict, write the lessons as one batch. Also for where a lesson belongs.
---

# Look back, then write the lessons

Full wording, layers and examples: `references/detail.md`.

## Steps

1. Check the previous batch's lesson pull requests merged; one closed unmerged put its rules in front of no one.
2. During the task, note feedback and act on it in the work; write no rule yet.
3. Start once the task is handed off (PR merged or with its reviewer), unasked. It stays on the visible task list until `feedback-ledger.sh check` passes. A look-back at an earlier hand-off does not cover later feedback: run it again.
4. A review of someone else's work ends the same way once it closes; your own misses across its rounds are the feedback.
5. List, don't recall: `feedback-ledger.sh list <transcript> | feedback-queue.sh annotate --transcript <transcript>` (`~/.claude/projects/<working directory, / as ->/<session id>.jsonl`). Review comments and QA rows are queued with `add`, so `annotate` lists them; `--extra <file>` is only for what never went through the queue. A queued item shows its verdict and reason beside it (`done`, `left`), so nothing is judged twice.
6. Give each item one verdict in the look-back ledger (`lookback-feedback.tsv` in the branch's ledger folder; always kept and updated, it blocks nothing): a lesson (and the rule id it became; a check, never prose only), covered (why it was still missed, what catches it now), a one-off call, or not feedback.
7. Give each lesson line tab-separated fields: `class:<one sentence>`, `examples:<a>; <b>` (two or more unlike), `must-not-fire:<a case the rule must leave alone>` (or `none, applies to all <reason>`), `mechanism:<check|guard|path-rule|skill|always-on>`, `why-not-higher:<why>` (unless `check`), `proof:<test, eval, script or box id>`, `held-by:<test file>[::<case>]`, `home:<skill or file>`, `purpose:<words quoted from its description>`.
8. Run `feedback-ledger.sh check --repo <checkout> --base <ref>` on every lesson PR. It fails on an item with no verdict, a lesson whose rule the PR does not add, a PR that changes no check file, and a test that still passes with the lesson's non-test changes reverted. A `git push` from a public repo (`public: true`) is held while the branch names a private client term from `~/.claude/kc-client-terms.txt` (`guard-client-terms.sh`).
9. Place each lesson at the first layer that holds it: check, guard, path-scoped rule, skill, always-on line (last, short, names its skill).
10. Then place it by purpose: read each candidate skill's description and put the lesson where it already fits, never in the nearest box; when none fits, propose a new skill. Questions and what not to do: `references/detail.md`, "Placing a lesson by purpose".
11. Apply the bar: it came from the person, a human reviewer or real harm; twice, or once at real cost; smaller than the problem; no rule already says it (widen that one).
12. When the thing to fix came from your last fix, or findings stop shrinking, stop and say so.
13. Discuss every lesson with the person, with the check that will hold it and what is left to judgement. Nothing is edited, prose included, until they type "approve the look-back" (or similar); record their words as `approved<TAB><their words>` in `lookback-feedback.tsv`. `guard-shape.sh` holds every edit on the look-back branch (name it `lesson-...`) until then, and a shape or plan approval never counts. Never write the words yourself.
14. Write the lessons as one batch, not one pull request per comment.
15. Tick the Checklist in the ledger folder's `checklist.md` (`- [x] §LBn ...`). It is a record: no push, PR or merge waits on it.

## Checklist

- [ ] §LB1 The lesson's class is named without the instance's code tokens: no backticked word, identifier, unit or file name from the feedback or the fix. Held by `feedback-ledger.sh check`.
- [ ] §LB2 The ledger line climbs a ladder: `ladder:<instance> -> <mechanism> -> <class>`, asking at each step what else it would catch. Held by `feedback-ledger.sh check`.
- [ ] §LB3 Three or more unlike examples, from different areas, none sharing a token with the instance, each held as a test fixture.
- [ ] §LB4 An existing rule, script or box whose purpose covers the lesson was widened before a new one was added (named in the PR description), or the description says why none could be.
- [ ] §LB5 The check catches the class, not only the token that bit: fixtures from unlike areas pass and fail it, the instance's own case among them; `must-not-fire:` names a case it leaves alone.
- [ ] §LB6 A correction became one imperative line in the repo file that acts on it: `CLAUDE.md` (write, run, test), `.claude/review-conventions.md` (review flags), `.claude/hand-off-checklist.md` (PR carries).
- [ ] §LB7 The line is specific to that repo; general advice goes in the portable rules, and a procedure goes in a skill the project file links to.
- [ ] §LB9 Each lesson sits in the skill whose description covers it (`home:`, `purpose:`), or a new one; a topic never names a role. Held by `feedback-ledger.sh check`, `check-skill-composition.sh`.
- [ ] §LB10 The person typed "approve the look-back" before any edit; the ledger's `approved` line quotes it. Held by `feedback-ledger.sh approval`, `guard-shape.sh`.
- [ ] §LB8 Those lines were written in the look-back with the task's other lessons and mentioned in the summary; only what auto memory would not derive is written down.

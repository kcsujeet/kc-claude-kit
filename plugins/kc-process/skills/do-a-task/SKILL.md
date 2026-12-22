---
name: do-a-task
description: "Runs a task from start to merged pull request, calling the skill for each step, debugging and review included. Use first, before any other skill, on \"fix this bug\", \"build this\", \"add this\", \"change this\", or a ticket link."
---

# Do a task

An expensive check whose result later work will throw away runs once, on the finished work. This skill is the only place that states the order of work; every other skill says what it does, not when. Each step names the skill that holds it; load it before doing the step.

## Order of work

1. **Plan:** assess (`kc-engineer:assess`: is it someone else's, the cause from the failing run) and reproduce each reported problem (`kc-engineer:reproduce-the-issue`; a review finding about behaviour too). Then on the task's branch shape it (`kc-engineer:shape-the-change`: a short plan, a quick sketch for a screen, what is skipped and why, the paths) and ask for one yes. The typed reply goes on the plan's approval line; edits wait for it.
2. **Build** with tests, as the role for the layer (`kc-engineer:staff-frontend-engineer`, `kc-engineer:staff-rails-engineer`). Showing the work is no step: the person looks when they want, nobody waits.
3. **Review once** (`kc-process:self-correct`, which calls `kc-reviewer:code-review` for the review and `kc-qa:test-the-change` for QA): default branch merged in and versions bumped, then skeptic, three reviewers, fixes, QA in the running app, fixes, all tests.
4. **Queue:** what arrives while work is under way is queued: say so in one line, carry on, and do the whole queue as one batch after the review. A question is answered at once, and only "stop" (or words to that effect) interrupts. When an item makes the current work pointless, say so in one line. What arrives during a batch is the next batch.
5. **Ship** with review and QA clean and the queue empty, with no question: write the pull request's text and grade the hand-off (`kc-process:ready-for-human-review`), run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/ship.sh" --transcript <session transcript>`, then commit, record the video, open the pull request and hand it to the reviewer.
6. **Later comments** (bots, reviewers, QA, the person) go through the same queue (`feedback-queue.sh add` for one from outside). Check each first, the person's too: right, do it; wrong or harmful, leave it, show why and carry on; the person has the last word. Reproduce a QA item in the app first. Test what changed, push once per batch, reply in one line per comment without asking.
7. **Merge** on the person's yes, naming what was dropped or moved; then **look back** (`kc-process:look-back`) and **clean up** (`kc-process:clean-up`).

- The person is asked twice: the plan and the merge. In between only for a product decision or a disagreement with something they sent.
- Delegating any of it: `kc-process:delegate`.
- The task is to review someone else's change: `kc-reviewer:code-review` finds the problems, `kc-reviewer:comment-on-pr` writes the comments; the steps above are for changes you make.

## Checklist

- [ ] §DT1 Assessed first (`kc-engineer:assess`) and each reported problem reproduced (`kc-engineer:reproduce-the-issue` §RP1): the task and its code are not someone else's, cause and fix presented before any build.
- [ ] §DT14 Before building, the person approved the plan in one ask; their typed reply is its approval line (`process-plan.sh check` passes). (N/A: the person set the steps themselves)
- [ ] §DT2 Shaped when the change stores something new, adds a unit or moves behaviour or data (`kc-engineer:shape-the-change`). (N/A: no new storage, unit or behaviour move)
- [ ] §DT12 Built as the role for each layer the change touches (staff frontend engineer, staff Rails engineer). (N/A: no layer has a role)
- [ ] §DT3 Build ran lint, types and affected tests only; the mistake a fix is for is named and what the fix adds is checked against it.
- [ ] §DT4 Committed and shipped only with a clean review, a clean QA and an empty queue (`ship.sh`), with no question asked; the merge waits for the person's yes.
- [ ] §DT5 Self-correct ran once on the finished change, without asking, and left no finding open that the person did not decide (`kc-process:self-correct`).
- [ ] §DT6 The code-overlap check ran again before the push (`task-claims.sh ... --since <start commit>`); when the default branch or another open pull request changed that code, the person was asked first.
- [ ] §DT7 The pull request was opened ready (or as the repo wants) from the body file the hand-off wrote.
- [ ] §DT11 Ready for human review confirmed the self-correct record matches the committed content and wrote its receipt before the push (`kc-process:ready-for-human-review`).
- [ ] §DT13 The session works from the repo or worktree it changes; when `remind-session-folder.sh` says otherwise, move the session there and tell the person in one line.
- [ ] §DT8 Look-back started once handed off: previous lesson PRs checked merged, feedback listed, lessons written as one batch, unasked (`kc-process:look-back`).
- [ ] §DT9 Every step the workflow owes (look-back, cleanup, follow-up, reply, re-check) is on the visible task list until done or deferred; open steps re-read and the skill each names loaded before a hand-off.
- [ ] §DT10 Cleanup done: session-started background work stopped; files made only to hand on (a video, an export, a scratch copy) removed once the copy that matters is confirmed; files the person asked for stay.

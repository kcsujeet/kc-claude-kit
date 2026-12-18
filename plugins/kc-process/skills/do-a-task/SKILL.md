---
name: do-a-task
description: Use when starting a task (a ticket, a bug, a feature, a review): the order of work from assess to look-back, and the skill that holds each step.
---

# Do a task

An expensive check whose result later work will throw away runs once, on the finished work. This skill is the only place that states the order of work; every other skill says what it does, not when. Each step names the skill that holds it; load it before doing the step.

## Order of work

1. **Assess** (`kc-engineer:assess`): is the task or its code someone else's, the cause from the failing run, then cause, fix and the rules it follows. Reproduce each reported problem inside it (`kc-engineer:reproduce-the-issue`); a review finding about behaviour is reproduced with it too, before it is fixed or dismissed. Then, on the task's branch, **shape the change and plan the steps** (`kc-engineer:shape-the-change`, for every task): the design plus what the work gets and what it skips (review rounds 0, 1 or 2, QA walk, video, rework), each with a reason, and the paths it stays inside; propose both in one message and ask once. A kit or docs change, say, gets one round and no walk. The person's typed reply goes on the shape file's approval line (`process-plan.sh path` prints it); the guards read the plan there, edits wait for it, and it stops counting once the work leaves those paths. Merging keeps its own approval.
2. **Shape** (`kc-engineer:shape-the-change`): only for code that stores something new, adds a unit or moves behaviour or data.
3. **Build:** as the role for the layer you change (`kc-engineer:staff-frontend-engineer` for interface code, `kc-engineer:staff-rails-engineer` for Rails), the change and its tests (lint, types, affected tests); no review fan-out or app walk yet.
4. **Self-correct** (`kc-process:self-correct`): merge the default branch in and bump versions first, then review and QA of your own change, with every finding fixed until clean. Write the pull request's text and grade the hand-off, then run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/go-ahead.sh" show --transcript <session transcript>`: it lists everything that would stop the commit, the push or the pull request. Fix those; only then the person looks at the result, and you **commit locally** once they say yes. Their one yes covers steps 5 and 6: `go-ahead.sh ship --words "<their words>"` prints the commands.
5. **Ready for human review** (`kc-process:ready-for-human-review`): record the video now, on the final version, with the servers still running; confirm the review matches the committed content and write the receipt.
6. **Push and open the pull request** from the body file, then hand it to the reviewer and move the ticket, with no further question; merging keeps its own approval; then **look back** (`kc-process:look-back`) and write the lessons as one batch, then **clean up** (`kc-process:clean-up`).

- Delegating any of it: `kc-process:delegate`. Stating what code or a tool does: `kc-engineer:check-claims`.

## Checklist

- [ ] §DT1 Assessed first (`kc-engineer:assess`) and each reported problem reproduced (`kc-engineer:reproduce-the-issue` §RP1): the task and its code are not someone else's, cause and fix presented before any build.
- [ ] §DT14 Before building, the person approved the per-step plan in one ask; their typed reply is the shape file's approval line (`process-plan.sh check` passes). (N/A: the person set the steps themselves)
- [ ] §DT2 Shaped when the change stores something new, adds a unit or moves behaviour or data (`kc-engineer:shape-the-change`). (N/A: no new storage, unit or behaviour move)
- [ ] §DT12 Built as the role for each layer the change touches (staff frontend engineer, staff Rails engineer). (N/A: no layer has a role)
- [ ] §DT3 Build ran lint, types and affected tests only; the mistake a fix is for is named and what the fix adds is checked against it.
- [ ] §DT4 Committed locally only after the person looked at the self-corrected change and approved committing; nothing pushed before the receipt.
- [ ] §DT15 The person saw the change only after `go-ahead.sh show` passed: default branch merged in, CI's commands run, pull request text written, commit guards passing. (N/A: nothing to commit)
- [ ] §DT16 One typed yes then covered commit, push, pull request, video, reviewer and ticket status (`go-ahead.sh ship`); only the merge was asked on its own. (N/A: nothing to commit)
- [ ] §DT5 Self-correct ran once on the finished change, without asking, and left no finding open that the person did not decide (`kc-process:self-correct`).
- [ ] §DT6 The code-overlap check ran again before the push (`task-claims.sh ... --since <start commit>`); when the default branch or another open pull request changed that code, the person was asked first.
- [ ] §DT7 The pull request was opened ready (or as the repo wants) from the body file the hand-off wrote.
- [ ] §DT11 Ready for human review confirmed the self-correct record matches the committed content and wrote its receipt before the push (`kc-process:ready-for-human-review`).
- [ ] §DT13 The session works from the repo or worktree it changes; when `remind-session-folder.sh` says otherwise, move the session there and tell the person in one line.
- [ ] §DT8 Look-back started once handed off: previous lesson PRs checked merged, feedback listed with `feedback-ledger.sh list`, lessons written as one batch, unasked (`kc-process:look-back`).
- [ ] §DT9 Every step the workflow owes (look-back, cleanup, follow-up, reply, re-check) is on the visible task list until done or deferred; open steps re-read and the skill each names loaded before a hand-off.
- [ ] §DT10 Cleanup done: session-started background work stopped; files made only to hand on (a video, an export, a scratch copy) removed once the copy that matters is confirmed; files the person asked for stay.

# Do a task detail

The full wording of boxes shortened to one line in `SKILL.md`, moved verbatim.

### §DT1

- [ ] §DT1 Assessed first (`kc-engineer:assess` §AS1): the task and its code are not someone else's (`task-claims.sh <key> --repo <owner/name> --path <file>... --since <commit>`), and the cause and fix were presented before any build.

### §DT14

- [ ] §DT14 Not every change is worth every step: a wording fix, a kit script or a docs page rarely needs two review rounds or a walk through a screen, and asking for each skip one guard at a time costs the person a message per guard. So once the branch exists (the approval must be typed on it), propose the plan in one message: each step, do or skip, and why, plus the paths the work stays inside. Write their reply, word for word, to the file `process-plan.sh path` prints (`$(git rev-parse --git-path kc-plan)/<branch>.tsv`):

  ```
  approved	yes, one round, no walk
  scope	plugins/kc-process/
  review	1	script change, no screen: one round finds what matters
  walk	skip	nothing to click through
  video	skip	no visual change
  ledger	do	carries lessons
  rework	skip	no reason to rewrite a fix
  ```

  `process-plan.sh check <file>` grades it. The commit and hand-off guards pass `review 0`, the ledger guard `ledger skip`, the rework guard `rework do`, the PR-body check `video skip`; self-correct reads `review` and `walk`. A file changed outside `scope` voids the plan, and every step is asked again. Merging always keeps its own approval.

### §DT8

- [ ] §DT8 The look-back started once the task was handed off: the previous batch's lesson pull requests checked merged first, feedback listed with `feedback-ledger.sh list`, lessons written as one batch, unasked (`kc-process:look-back`).

### §DT9

- [ ] §DT9 Every step the workflow owes (look-back, cleanup, follow-up, reply, re-check) is on the visible task list until done or deferred; before a hand-off or status change the open steps were re-read and the skill each names loaded.

### §DT10

- [ ] §DT10 Cleanup done: background work and child processes the session started are stopped, and files made only to hand on (a rendered video after upload, an export after sending, a scratch copy) are removed once the copy that matters is confirmed; files the person asked for stay.

# Do a task detail

The full wording of boxes shortened to one line in `SKILL.md`, moved verbatim.

### §DT1

- [ ] §DT1 Assessed first (`kc-engineer:assess` §AS1): the task and its code are not someone else's (`task-claims.sh <key> --repo <owner/name> --path <file>... --since <commit>`), and the cause and fix were presented before any build.

### §DT14

- [ ] §DT14 Not every change is worth every step: a wording fix, a kit script or a docs page rarely needs two review rounds or a walk through a screen, and asking for each skip one guard at a time costs the person a message per guard. So the plan is made once, in the shape (`kc-engineer:shape-the-change`), and approved with it: design and steps are proposed in one message, and one reply from the person approves both. The steps sit in the shape file (`process-plan.sh path` prints it, `$(git rev-parse --git-path kc-shape)/<branch>.md`); there is no second plan file:

  ```
  - [x] §SH17 approval: "yes, one round, no walk"
  ## Plan
  - path: plugins/kc-process/
  - step review: 1 | reason: script change, no screen: one round finds what matters
  - step walk: skip | reason: nothing to click through
  - step video: skip | reason: no visual change
  - step rework: skip | reason: no reason to rewrite a fix
  ```

  The approval counts only when its words are the whole of a message the person typed (`process-plan.sh approved`): the agent's own words, a peer session's message and a `trivial:` line never do, and `guard-shape.sh` refuses every edit in the checkout until it is on file. `process-plan.sh check <file>` grades the plan. The commit and hand-off guards pass `review 0`, the rework guard `rework do`, the PR-body check `video skip`; self-correct reads `review` and `walk`, and `review-lock.sh start` for a round past the `review` count is refused (the person types "approve extra round" to allow one). The plan holds for the branch's life, review and QA fixes included. A file changed outside the `path:` lines voids the approval and edits are blocked again: say "The plan has grown. Here's the new shape. It now needs N rounds and a QA walk because ...", and wait for a new typed approval. Merging always keeps its own approval.

### §DT8

- [ ] §DT8 The look-back started once the task was handed off: the previous batch's lesson pull requests checked merged first, feedback listed with `feedback-ledger.sh list`, lessons written as one batch, unasked (`kc-process:look-back`).

### §DT9

- [ ] §DT9 Every step the workflow owes (look-back, cleanup, follow-up, reply, re-check) is on the visible task list until done or deferred; before a hand-off or status change the open steps were re-read and the skill each names loaded.

### §DT10

- [ ] §DT10 Cleanup done: background work and child processes the session started are stopped, and files made only to hand on (a rendered video after upload, an export after sending, a scratch copy) are removed once the copy that matters is confirmed; files the person asked for stay.

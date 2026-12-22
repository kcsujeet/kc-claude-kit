# Do a task detail

The full wording of boxes shortened to one line in `SKILL.md`, moved verbatim.

### §DT1

- [ ] §DT1 Assessed first (`kc-engineer:assess`) and each reported problem reproduced (`kc-engineer:reproduce-the-issue` §RP1): the task and its code are not someone else's (`task-claims.sh <key> --repo <owner/name> --path <file>... --since <commit>`), and the cause and fix were presented before any build.

### §DT14

- The plan and its skips are approved in one reply. They sit in the shape file (`process-plan.sh path` prints it); there is no second plan file:

  ```
  - [x] §SH17 approval: "yes, one round, no QA"
  ## Plan
  - path: plugins/kc-process/
  - step review: 1 | reason: script change, no screen: one round finds what matters
  - step qa: skip | reason: nothing to click through
  - step video: skip | reason: no visual change
  ```

  The approval counts only when its words are the whole of a message the person typed (`process-plan.sh approved`): the agent's own words, a peer session's message and a `trivial:` line never do, and `guard-shape.sh` refuses every edit in the checkout until it is on file. The hand-off guard passes `review 0`, the PR-body check `video skip`. A file changed outside the `path:` lines voids the approval: say what grew and wait for a new typed approval. Merging always keeps its own approval.

### §DT8

- [ ] §DT8 The look-back started once the task was handed off: the previous batch's lesson pull requests checked merged first, feedback listed, lessons written as one batch, unasked (`kc-process:look-back`).

### §DT9

- [ ] §DT9 Every step the workflow owes (look-back, cleanup, follow-up, reply, re-check) is on the visible task list until done or deferred; before a hand-off or status change the open steps were re-read and the skill each names loaded.

### §DT10

- [ ] §DT10 Cleanup done: background work and child processes the session started are stopped, and files made only to hand on (a rendered video after upload, an export after sending, a scratch copy) are removed once the copy that matters is confirmed; files the person asked for stay.

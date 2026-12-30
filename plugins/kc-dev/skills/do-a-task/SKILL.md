---
name: do-a-task
description: "Runs a coding task from start to merged pull request and says which skill does each step. Use first on \"fix this bug\", \"build this\", \"add this\", \"change this\", or a ticket link."
---

# Do a task

## Order of work

1. **Understand.** For something broken, load `kc-dev:debug`; for something slow, `kc-dev:optimize`; for code that has become hard to change, `kc-dev:refactor`. For anything else, read the request, what it links to and the code it touches.
2. **Plan** with `kc-dev:plan` and ask for one yes. Skip the question for a small, clear change inside one unit: say in a line what you will do, and do it.
3. **Build** on a branch, tests first. The rules for each file load when you open it.
4. **Finish** with `kc-dev:finish`: one review, the fixes, a real try-out, the pull request.
5. **Answer comments** as one batch. `kc-dev:finish` says how to watch for them. Check each one first, the person's too: fix it, or show it is wrong.
6. **Merge** only on the person's yes, with `KC_MERGE_APPROVED=1` in front of the command. Pull requests built on each other land together, with `gh stack merge <last>`; it reads a number as a stack's own number first, then as a pull request's.
7. **Afterwards**, in this order:
   - Check the change in production, as `kc-dev:finish` says under Watching.
   - Load `kc-dev:write-lessons` when the person corrected something worth keeping.
   - Load `kc-dev:clean-up`.

## Working with the person

- Ask twice: for the plan and for the merge. In between, ask only what is theirs to decide: a product choice, more scope, something that cannot be undone. Give the options and your pick.
- A question gets an answer, not an edit.
- A request that arrives while you work waits until the current step is done. Say so in a line, then do it. "Stop" means now.
- An idea the person turned down stays down. Note it with their reason, tell every agent you brief, and do not offer it again under another name.
- Build only what was asked. A problem a review finds is fixed or named as `kc-dev:finish` says; name other work you see as a follow-up.
- Keep what people already rely on unless the task asks to change it.

## Reporting results honestly

- When a test or check fails, say so and show the output.
- A required step is done, or named as not done with why. Never offer it as optional: naming a gap does not close it.
- Count numbers about your own work from the record; call an estimate an estimate.
- Before saying what code, a tool or a rule does, look at it in this session. Before saying "I can't confirm", check every source that could settle it.
- When a search covered only part of something, say which part.

## Sending work to other agents

- Do it yourself when it takes a handful of calls. Hand over only separate work, such as reading many files.
- Let a script do the mechanical part first; send an agent only what is left to judge.
- Give each agent one narrow job, the files, what done looks like and what is already ruled out. Ask for a short answer back.
- Check what an agent reports before passing it on.

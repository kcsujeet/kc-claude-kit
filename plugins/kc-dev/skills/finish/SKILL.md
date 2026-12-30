---
name: finish
description: "Takes a change you built to a pull request: reviews it once, fixes what that finds, tries it out, runs the checks and opens the pull request. Use when a change is done, or on \"self-review\", \"open a PR\", \"is it ready?\"."
---

# Finish a change

## Steps

1. Commit your work, then merge the default branch in, so everything below looks at the final code.
2. Review it once with `kc-dev:review`. A clean `check-answers.sh` records it, and no pull request opens without that record.
3. Fix every finding in a file the change touches, or show it is wrong. One elsewhere is named to the person, with a ticket proposed. A fix that changes behaviour gets a test that fails without it. Ask the person only about a product choice; moving a finding to a ticket needs their yes.
4. Do not start another review for the fixes. Read your own diff of them again. Send one bug reviewer only when they add a new risk (data, sign-in, money) or more than 200 lines. When a fix adds a code file, send one bug reviewer and record the review again.
5. Try the change with `kc-dev:test`, the way its user meets it. A clean `check-tried.sh` records that too.
6. Run the repo's tests, types and lint, once, on the final code.
   - Then see whether the tests would notice a bug: `node "${CLAUDE_PLUGIN_ROOT}/skills/test/scripts/plant-bugs.mjs" --run "<command for the tests of the changed files>"`. It breaks the changed lines one at a time and lists each break no test noticed. Add the missing check, or say why that line needs none. Pass on how many breaks it tried.
7. Write the pull request with `kc-dev:write-for-humans`. For a visible change, attach screenshots and a video (`kc-dev:record-change-walkthrough`).
8. Commit the rest, push, open the pull request and ask for the usual reviewer. No question is needed for this. Pull requests built on each other are linked as a stack right away: `gh stack link <first> <second> ...`. Update them with the stack's own rebase (`Rebase stack` on GitHub), since a merge of the default branch breaks the straight line a stack needs.
9. After every push, run `bash "${CLAUDE_PLUGIN_ROOT}/skills/finish/scripts/watch-checks.sh" <pull request>` in the background. When it ends, say what passed, what failed and why, without being asked.
10. Watch the pull request until it is merged or closed, then check it in production, without being asked. See Watching below.

- Asked "is it ready?", answer from the steps above: say what is done and what is missing.

## The pull request

- What was wrong or missing, what changed, how to test it. A reader with no background understands the first two lines.
- Say what could go wrong and how to undo it, when that is not obvious.
- A change that touches many places gets a test report with screenshots of before and after, linked on the first line.
- That report has more pictures than text, a light background in neutral colours, and headings that say what was fixed ("Enter picked the wrong row"), not the steps.
- No "close", "fix" or "resolve" before a ticket number unless the merge should close it: the tracker ignores a "not".
- Follow the repo's template, and `.claude/hand-off-checklist.md` when it has one.
- Leave out the story of how it was made.

## Watching

- A pull request you open is yours until its change works in production. Opening it, an approval and the merge are steps on the way, not the end.
- Before the merge: handle checks, conflicts and comments without being asked. Watch each one you opened or took over, unless you merge it yourself right away.
- For each pull request you open for the person, also each one in a stack: bind it (`mcp__ccd_pr__bind_pr`), turn on Auto-fix (`mcp__ccd_pr__set_monitor` with `auto_fix` and `address_comments` true) and say it is on. Where the app has these tools this is part of opening it, so do not ask or offer.
- When the app refuses, do not work around it: pass on what it says the person can do ("Linked by Claude" on the pull request's row), and keep the watcher running. Auto-merge stays off, and the merge waits for their yes.
- After the merge: find out when it is live, try it there the way its user would, and look at the error records for something new. Tell the person what you saw.
- A change behind a switch is checked at each step it is turned on. Something wrong there is yours to fix or undo; undoing it, like any change to production, waits for the person's yes.
- Not live yet: say so and what is still to be checked. Never report merged as done.
- Run this in the background; a new event wakes you:

```bash
bash "${CLAUDE_PLUGIN_ROOT}/skills/finish/scripts/watch-pr.sh" <pull request url>
```

- It ends at the first event, or when it reconnects and the pull request has changed meanwhile. Start it again first, then read the reviews, comments and state. A bare `gh event listen` misses what happens while it is disconnected.
- A plain comment in the conversation sends no event, so read those each time too. Your own replies do send one.
- When a session starts again, the listener is gone: start it and read the pull request.
- Answer comments as `kc-dev:do-a-task` says. A push can cancel an approval: look, and say so.
- An approval is not a yes to merge. Tell the person it is approved, and ask.
- When `gh` has no `event` command or the listener fails, say that you are not watching.

## What to tell the person

- The link first, then what changed.
- A failing test or check, with its output.
- What was not tested or was left out, and why.
- Findings you set aside, with their proof.

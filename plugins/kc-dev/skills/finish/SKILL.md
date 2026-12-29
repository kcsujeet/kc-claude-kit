---
name: finish
description: "Takes a change you built to a pull request: reviews it once, fixes what that finds, tries it out, runs the checks and opens the pull request. Use when a change is done, or on \"self-review\", \"open a PR\", \"is it ready?\"."
---

# Finish a change

## Steps

1. Commit your work, then merge the default branch in, so everything below looks at the final code.
2. Review it once with `kc-dev:review`.
3. Settle every finding: fix it, or say why not. A fix that changes behaviour gets a test that fails without it. Ask the person only about a product choice.
4. Do not start another review for the fixes. Read your own diff of them again. Send one bug reviewer only when they add a new risk (data, sign-in, money) or more than 200 lines.
5. Try the change with `kc-dev:test`, the way its user meets it.
6. Run the repo's tests, types and lint, once, on the final code.
   - Then see whether the tests would notice a bug: `node "${CLAUDE_PLUGIN_ROOT}/skills/test/scripts/plant-bugs.mjs" --run "<command for the tests of the changed files>"`. It breaks the changed lines one at a time and lists each break no test noticed. Add the missing check, or say why that line needs none. Pass on how many breaks it tried.
7. Write the pull request with `kc-dev:write-for-humans`. For a visible change, attach screenshots and a video (`kc-dev:record-change-walkthrough`).
8. Commit the rest, push, open the pull request and ask for the usual reviewer. No question is needed for this. Pull requests built on each other are linked as a stack right away: `gh stack link <first> <second> ...`. Update them with the stack's own rebase (`Rebase stack` on GitHub), since a merge of the default branch breaks the straight line a stack needs.
9. After every push, run `bash "${CLAUDE_PLUGIN_ROOT}/skills/finish/scripts/watch-checks.sh" <pull request>` in the background. When it ends, say what passed, what failed and why, without being asked.

- Asked "is it ready?", answer from the steps above: say what is done and what is missing.

## The pull request

- What was wrong or missing, what changed, how to test it. A reader with no background understands the first two lines.
- Say what could go wrong and how to undo it, when that is not obvious.
- Follow the repo's template, and `.claude/hand-off-checklist.md` when it has one.
- Leave out the story of how it was made.

## What to tell the person

- The link first, then what changed.
- A failing test or check, with its output.
- What was not tested or was left out, and why.
- Findings you did not fix.

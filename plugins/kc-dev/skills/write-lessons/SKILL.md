---
name: write-lessons
description: "Turns corrections and review comments from a finished task into rules or checks that stop them happening again. Use on \"write the lessons\", \"look back\", \"remember this for next time\", or after a merge with feedback."
---

# Write lessons

## Steps

1. Go through the session and the pull request, and list each correction: the person's, a reviewer's, a tester's. Do not work from memory.
2. Keep one only when it could happen again and cost something. Drop choices made for one place.
3. Name the habit behind it: what kind of mistake is it, and where else would it bite? When you cannot name two unlike examples, it is not a rule yet.
4. Look for a rule that already says it. When there is one, find out why it did not work and fix or widen that instead of adding another.
5. Put it where it will be met:
   - a lint rule, type, test or script, when one can catch it;
   - the rules page for the kind of file, or the repo's `.claude/rules/`, when it is about writing code;
   - the skill for the job, when it is about how to work;
   - the repo's `CLAUDE.md`, only when every session needs it.
6. Prove it: the check fails on the old mistake and stays quiet on correct code.
7. Show the person the list and the wording. Write nothing until they agree.
8. Open one pull request for the batch.

- Take out names, tickets and details of the project it came from when the rule goes to a public place.
- **Keep the rules few and short.** Each line takes attention from the others, so a rulebook that only grows gives worse work.
  - A lesson is a line or two, in one place, without its story. A check that holds it needs no rule beside it.
  - For each line you add, take one out: said twice, held by a check, or never needed.
  - A kit's size test fails when it grows too long. Shorten it; only the person raises the limit.

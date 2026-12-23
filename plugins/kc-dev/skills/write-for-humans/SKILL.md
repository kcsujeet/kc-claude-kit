---
name: write-for-humans
description: "How to write text a person reads: chat messages, ticket notes, pull request descriptions, comments. Problem first, short plain sentences, numbers as evidence. Use before drafting or sending such text."
---

# Write for humans

## Rules

- Start with what the reader sees or needs: what is wrong, or the answer. Then the cause, then the fix.
- One idea per sentence, under 25 words, in everyday words. The reader should not have to open the code.
- Put the verb early: "A background job uploads the files", not "Uploading the files is done by a background job".
- Give a number its own short sentence, with what was measured and how often. One run is an example, not a result.
- Back a big claim ("nothing was lost", "it works everywhere") with how it was checked, or say what was not checked.
- Tell a result the way it went: what was tried, what failed, what worked. A first answer that turned out wrong is part of it.
- Two sentences to a paragraph at most.
- Be humble and plain: no ruling tone, no praise opener, no softener at the end, no emoji, no em dash.
- Do not start or end a set of messages alike.
- Say only what helps this reader. Leave out how you got there.
- Match how the person writes in that place.

## Before sending

1. Run `bash "${CLAUDE_PLUGIN_ROOT}/skills/write-for-humans/scripts/check-writing.sh" <file>...` on a longer text, and fix what it prints.
2. Read a shared document again just before changing it.
3. Text sent in the person's name is shown to them first, word for word, and sent on their yes. Their own pull requests are the exception: the description and the replies there go out without asking.

## Example

- Before: "Refactored the export handler to enqueue post-commit, mitigating a race condition."
- After: "Some exports were missing the last order. They started before the order was saved. They now start after it."

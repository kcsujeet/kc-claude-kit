---
name: write-for-humans
description: "How to write text a person reads: chat messages, ticket notes, pull request descriptions, comments. Problem first, short plain sentences, numbers as evidence. Use before drafting or sending such text."
---

# Write for humans

## Rules

- Start with what the reader sees or needs: what is wrong, or the answer. Then the cause, then the fix.
- One idea per sentence, under 25 words, in everyday words. The reader should not have to open the code.
- Ask for a change the way you would say it across a desk: "Please trim it once and save it in a variable." Leave out how the code copes with it.
- Name the thing each time. "That hook", "both places" and "the rule" make the reader search for what you mean.
- Put the verb early: "A background job uploads the files", not "Uploading the files is done by a background job".
- Give a number its own short sentence, with what was measured and how often. One run is an example, not a result.
- Back a claim about what works, what is broken or how code behaves with what you saw or read just now, or say it was not checked. A failing unit test of a part does not show a user can meet the bug.
- Tell a result the way it went: what was tried, what failed, what worked. A first answer that turned out wrong is part of it.
- Two sentences to a paragraph at most.
- Be humble and plain: no ruling tone, no praise opener, no softener at the end, no emoji, no em dash.
- Do not start or end a set of messages alike.
- Say only what helps this reader. Leave out how you got there.
- Match how the person writes in that place.

## Before sending

1. Run `bash "${CLAUDE_PLUGIN_ROOT}/skills/write-for-humans/scripts/check-writing.sh" <file>...` on a longer text, and fix what it prints.
2. Read each text back as someone who has not seen the code or this chat. After each sentence, say what they would do next. When you cannot, or would have to explain it, write it again in simpler words.
3. Read a shared document again just before changing it.
4. Text sent in the person's name is shown to them first, word for word, and sent on their yes. Their own pull requests are the exception: the description and the replies there go out without asking.

## Example

- Before: "Refactored the export handler to enqueue post-commit, mitigating a race condition."
- After: "Some exports were missing the last order. They started before the order was saved. They now start after it."

- Before: "Always pass `filter`, left undefined when there is no search. An early return would replace the ternary."
- After: "Please use a simple `if` here. The long `? :` is hard to read."

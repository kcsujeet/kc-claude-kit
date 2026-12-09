---
name: write-for-humans
description: "Writing rules for any text a person reads: review comments, replies, chat or DM messages, PR descriptions, ticket notes. Problem first, short plain sentences, steps in everyday words, numbers as evidence, no stock openers. Use before drafting or sending such text."
user-invocable: false
---

# Write for humans

Load this before drafting any text a person will read, under the user's name or your own. Full wording and a worked example: `${CLAUDE_PLUGIN_ROOT}/skills/write-for-humans/references/detail.md` (read the `### ` section of each box that applies before drafting).

## Steps

1. Draft in this order: what the reader sees (slow, wrong, broken), the cause, the fix.
2. Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/check-writing.sh" <text-file>...` on the draft (several files are one set); fix every line it prints.
3. Walk the checklist below, then show the text.

## Checklist

- [ ] Tick every box for each text you write. Report each: PASS, FAIL (quote it) or N/A (why).

- [ ] §WH1 Problem first: open with what the reader sees (slow, wrong, broken), then the cause, then the fix; never the mechanism first.
- [ ] §WH2 One idea per sentence, none over 25 words, in everyday words; the reader never has to open the code to follow it. Held by `check-writing.sh`.
- [ ] §WH3 The verb comes early: a few words of subject, never a long phrase before it ("Running the upload in a job after checkout keeps it fast" becomes "A background job uploads the files").
- [ ] §WH4 Steps in plain words ("starts after the payment finishes", not "enqueued after the commit"). Held by `check-writing.sh`, which lists step words.
- [ ] §WH5 A number gets its own short sentence, as the evidence for the claim before it, with what it was measured on.
- [ ] §WH6 Short paragraphs: the problem, the cause and the fix each on their own, at most 2 sentences. Held by `check-writing.sh`.
- [ ] §WH7 No stock opener or closing shape: no two texts of a set start or end alike (a run of "Could we ...?"). Held by `check-writing.sh`.
- [ ] §WH8 Tone: humble and plain, never a ruling or curt; no em dash, emoji, greeting, praise opener or softener close; in the user's own voice, as their past messages in that place read.
- [ ] §WH9 Proof only when it helps the reader: asked for, usable by them, or backing a review point; otherwise the result and nothing after it.

# Write for humans: wording and example per box

The rules for any text a person reads: review comments and replies, chat and direct messages, PR descriptions, ticket notes. Load it before drafting any such text.

### §WH1. Problem first

- The reader wants to know what is wrong for them, then why, then what changes. Open with what a person sees (slow, wrong, broken), in the words they would use.

- Then the cause, one idea. Then the fix, with what it changes for the person.

- In a review comment the reader knows what would change by the end of the second sentence. Opening with the problem is fine (it is how people talk); a paragraph of rationale before the ask is not.

- A first sentence that names a mechanism and no visible effect fails this box. No script can tell, so read the first sentence as the reader: do they know what hurts?

- Worked example (neutral shop). The first text names the lock first and the effect last; the second is the same facts in the order above:

- Bad:
```text
Each file uploads while the order row is locked, and that lock holds until the checkout transaction commits. On a dev DB copy, Place Order took 8.1s with four attachments and 0.24s without. Running the upload in a job enqueued after the checkout commits, with the order and receipt ids, keeps checkout fast and the lock short.
```

- Good:
```text
Place Order is slow when the order has attachments. On a dev DB copy it took 8.1s with four attachments, and 0.24s with none.

The attachments are uploaded during the checkout step, while the order row is locked. So the lock stays on until every file has uploaded.

Fix: upload the attachments in a background job that starts after checkout finishes, and pass it the order and receipt ids. Checkout stays fast and the lock stays short.
```

- What changed, in order: the problem moved first (WH1); the long first sentence became two short ones (WH2); the subject of the last sentence went from "Running the upload in a job enqueued after the checkout commits" to "upload ... in a background job" with the verb first (WH3); "enqueued after the checkout commits" became "starts after checkout finishes" (WH4); the numbers got their own sentence (WH5); three short paragraphs replaced one block (WH6).

- `check-writing.sh` fails the first text (a paragraph of three sentences, a 25-word sentence, the word "enqueued") and passes the second; `tests/check-writing.test.sh` reads both from this file.

### §WH2. One idea per sentence

- Write so a ten-year-old could follow it: short sentences, everyday words, straight to the point, grounded and humble. The reader is an engineer: say what is hard and what would help, and skip the theory and the stage-setting (no recap of what the author already did, no design explained back to them).

- Words like "drift", "passthrough", "predicate", "derive", "co-locate", "invariant" and "semantics" get swapped for plain ones ("stay the same", "only hands it on", "condition", "work out").

- Real comments in this voice:
  - "I find this whole section very hard to read. This can be simplified in my opinion."
  - "Would be better to create meaningful named variables for these conditions and reuse the variables."

- Stage-setting, first as drafted and then as a person would write it (neutral domain):

- Bad:
```text
Thanks for the update, the totals now come from one place and the tests moved into the shared suite. The discount is still worked out in two places, the cart summary and the receipt, and since those use different rounding they can disagree, so it would be simpler to have one helper that both read, which would also let the rounding fix at the end go.
```

- Good:
```text
The cart and the receipt still work out the discount separately, so they can disagree on a 3-for-2 order. I think one shared helper is enough, and then the rounding fix isn't needed.
```

- "Simple words" is a check you run, not a box you tick from memory. It slips most when a draft explains a design, because it gets written the way the code was just read. Reread the draft as its reader and walk three failure modes:
  - **Hard words:** a technical or abstract word where an everyday one works. "Where the items come from" beats "the data source", "the cache" or "normalization".
  - **Long sentences:** any sentence over about 25 words, or one that stacks two reasons with "since ... so ...". Split it.
  - **Needs the code:** a sentence the reader could only follow by opening the files. Say what it does or what the user sees instead.

- Code names are not the problem. Naming the piece you mean helps the reader, so keep them; it is the hard words and stacked sentences around them that lose people. A real reply, first as drafted and then as approved (names changed):

- Bad:
```text
The table and the add buttons are already shared (`ItemsTable`, `AddItemButton`, `AddManyItemsButton`), so what's left per screen is only where the rows come from and how they're shown. The invoice reads them from the invoice's cache with the invoice's formatters and labels, while the order loads them with its own query and the account's formatters, which is why `ItemForm` takes them as a slot.
```

- Good:
```text
Most of it is already shared: `ItemsTable`, `AddItemButton` and `AddManyItemsButton` are used on both screens. The only part that's different is where the items come from, so each screen hands its own list to the form.
```

- Concrete examples beat abstract principles. No press-release phrasing: "demonstrably", "a real fix", "worth shipping on its own", "well-scoped", "robust", "elegant". Say "fixes the bug" or "this breaks when X". Read each draft aloud; if it sounds like an announcement, write the plain statement.

- `check-writing.sh` fails a sentence over 25 words. For review comments `check-draft-format.sh` also fails a stretch of 14 or more words with no comma or pause, and a list of hard words.

### §WH3. The verb comes early

- A subject of a dozen words makes the reader hold it in mind until the verb arrives. Keep the subject to a few words and put the verb right after it.

- Bad: "Running the upload in a job started after checkout commits, with the order and receipt ids, keeps checkout fast." Good: "A background job uploads the files after checkout finishes. Checkout stays fast."

- A sentence that opens with an -ing phrase or a long "that ..." clause is the usual sign. No script decides it reliably, so reread each sentence and ask where its verb is.

### §WH4. Steps in plain words

- Say what happens to the person or the data, not what the code does: "starts after the payment finishes", not "enqueued after the commit"; "runs the report", not "invokes the report job".

- `check-writing.sh` fails the step words it lists: enqueue, dequeue, instantiate, invoke, in any form.

### §WH5. Numbers in their own short sentence

- A number is the evidence. Give it its own short sentence right after the claim it backs, with what it was measured on: "On a dev DB copy it took 8.1s with four attachments, and 0.24s with none."

- Not buried in the middle of a sentence about the cause or the fix. No script decides it; read the sentence that holds each number.

### §WH6. Short paragraphs

- Problem, cause and fix each get their own paragraph (a line of text, a blank line between). A paragraph holds at most two sentences; a bullet counts as a paragraph.

- `check-writing.sh` fails a paragraph of three or more sentences. `--comments` (and `--drafts`) skip this: a review comment is one short paragraph, and its length is held by `check-draft-format.sh`.

### §WH7. No stock opener or closing shape

- Plainly say what is hard or wrong, then what would help, the way a person would say it out loud. No phrase is the house opener: "Could we", "Worth" and "Would be better" are each fine once in a while, but a set where the texts share an opener or a sentence shape reads like a template, and the reader notices.

- Read the set side by side; if two open or end the same way, rewrite one. Ask a question only when it is a real question. No bare command as the opener (`Drop`, `Rename`, `Move`, `Use`).

- `check-writing.sh` fails a set where two texts open with the same two words, or whose last sentences start with the same two words, and names the later one. A one-sentence text ("Fixed in <sha>.") is left out.

### §WH8. Tone

- Grounded and humble, always, at any length: write the way you would talk to a teammate you respect, plain and never rude. Brevity does not excuse curtness: "Addressed in <sha>" is fine, "Yep, fixed" is curt. The label of a review comment already signals its weight.

- No em dash (use a period, comma, parentheses or semicolon). No emoji, anywhere in a text, and no greeting such as "Hey". No attribution footers ("Generated with ...").

- No praise or emphasis opener when accepting feedback ("Good catch", "Good call", "Fair point", "Real bug", "Nice find"). State the action: "Switched both keys to `.filled`. Done in <sha>." Context, if the change is non-obvious, comes after, in one neutral line.

- No accusations or assumptions about the author's process. Describe the technical issue directly. No phrasing that sounds like a ruling ("Declining", "Rejecting", "Not doing this", "I'd rather", "Keeping it as is"), even when the code stays the same. No stock closes ("if that's okay", "happy to change it if you'd prefer").

- Declining sounds human: humbly, then the reason in plain words. "I think" is not a formula either; the goal is sounding like a person, not a phrase on every reply.

- Bad, reads as a ruling:
```text
I'd rather keep it, since the old version crashes when the record is missing.
```

- Bad, polite by formula:
```text
The old version crashes when the record is missing, so I'll keep this one if that's okay :)
```

- Good, humble and plain:
```text
I think we need this lock here. Without it, a customer could start paying for an order right after the check, and the delete would quietly remove their payment too. The lock makes the payment wait and then fail cleanly.
```

- A text sent under the user's name (a tracker comment, a chat message), not only a PR comment, follows the user's own voice: check it against a few of their past messages in that place and match their casing, length, punctuation, link placement and words. A draft tidier than their past messages is not their voice. No option headings, bold labels or "(my recommendation)" tags; a recommendation is one plain sentence.

- A question or decision for a tracker or chat, in the user's voice: open with "Hey @Name, a question on <topic>.", give the situation in a few plain sentences with the number that matters, lead into choices with "So I think we have 3 options:" and a numbered list (each one or two plain sentences saying what the reader would see), and close with the ask ("Let me know which one you think works best."). No sign-off beyond the ask.

- `check-draft-format.sh` fails an em dash, an emoji and a praise opener in a review comment; `guard-github-post.sh` denies an emoji or a softener close in a posted body.

### §WH9. Proof only when it helps the reader

- Proof (how you tested, the exact error, a repro, an example) belongs in a text in three cases: the reader asked for it; the reader will understand it and use it (QA gets the steps you tried, a lead who only needs the outcome gets the result); or you are making a point in a review (a bug comes with a short repro, a suggestion with an example of the change). Otherwise say the result and stop.

- Each of these is checked on its own:
  - **Proof nobody needed:** test steps, exact error text or the list of cases tried, in a status reply to someone who only needs the outcome.
  - **Bold labels in lists:** plain list items, no bold heads.
  - **Code formatting on words people read:** an error message or a UI label goes in quotes ("id cannot be changed"); backticks are for code names and values.
  - **A closing line that repeats:** drop a last sentence that restates the point or cites someone else's decision ("The PM said matching is fine, so no change here").

- A real status reply to a lead, first as drafted and then as the user sent it:

- Bad:
```text
2. Removing an item from the invoice only: no change, it matches the old editor. I tried each permission on its own. With "Edit non-price fields" on it works; with only the price permission, or none, it's blocked in both editors. The rule is in the backend, so nothing changes there.
```

- Good:
```text
2. Removing an item from the invoice only: no change, it matches the old editor.
```

- The same test steps stayed in the reply to QA, because QA checks them.

### §WH10. Shown before sent

- Show the full final draft, real links and names in place, then ask. Send it only after their next answer.
- A comment or reply on the user's own pull request needs no yes.
- Showing the draft and sending it in the same message, or changing even one word after they approve, means they approved something they never saw. Show it again.

### §WH11. Read again before written to

- Someone else may have changed it since you last read it. Fetch it, then write. Find a row by its content, not by its old number.

### §WH12. Read back what a tool transformed

- An editor, a formatter or an importer can drop links, lists or line breaks. Read the saved text back and fix what it lost.

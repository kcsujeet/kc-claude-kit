---
name: test
description: "Tries a finished change the way its user would: a screen, an API, a job, an email or an export. Use on \"does this work?\", \"QA this\", \"check the UI\", \"is this easy to use?\", \"test this end to end\"."
---

# Test a change

Passing unit tests do not show that a person can use it. Run the real thing.

## Steps

1. Run `bash "${CLAUDE_PLUGIN_ROOT}/skills/test/scripts/list-uses.sh" --out <file>`: each changed file and what uses it. For each row pick the surfaces below that apply; a row that is not a screen is tried on each screen that shows it.
2. Use realistic data: long names, empty lists, old records, a second user role.
3. Try the normal path, then the ways it goes wrong.
   - A row that says `compare with the other version`, or any part that takes another's place: measure it against the old one and what sits beside it, in every state and everywhere it is used, before you call it reviewed. For a screen, run `node "${CLAUDE_PLUGIN_ROOT}/skills/test/scripts/compare-versions.mjs" --help`. For the rest, give both the same input and compare all that comes out. The old one is a checklist, not the goal: for each difference say which one is better for the person using it, and fix in the new one what is wrong in both.
4. Keep a failure as you found it. Never adjust the data until it passes.
   - Search for its kind everywhere at once, before you fix that one alone.
5. Go again after a round that found something, in a different way: random steps, another role, another size, the keyboard. Do it without being asked, until a round finds nothing. Write each under the list: `round 1: 3 found: <how you looked>`, `round 2: 0 found: <how>`.
6. Answer every row under the list, `3 tried: <what was seen>` or `3 not tried: <reason>`, then run `bash "${CLAUDE_PLUGIN_ROOT}/skills/test/scripts/check-tried.sh" <file>`. Report what you did, what you saw and what you could not check. Use a visible browser only when the person asks to watch.

## Screen

- Read `${CLAUDE_PLUGIN_ROOT}/skills/test/references/screens.md` first.

## API

- Call it as its real client does, not through the code.
- Get each answer it can give: success, bad input, not allowed, not found, the same call twice.
- Read what was stored. Call it the old way too.

## Background job

- Start it as production does, with many items, one bad item and none.
- Run it twice and interrupt it once: nothing happens twice.
- Read the result and what a failure leaves in the log.

## Email

- Trigger it through its flow and open the message that arrives.
- Check recipient, sender, subject, links and leftover placeholders. View it narrow.
- Check it is sent once, and not when it should not be.

## Export

- Make it as a person does and open it in the tool they use.
- Compare counts and totals with the source. Try an empty one and a large one.

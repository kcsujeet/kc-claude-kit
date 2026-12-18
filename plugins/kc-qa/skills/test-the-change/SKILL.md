---
name: test-the-change
description: "Check a finished change the way QA would, on its surface: screens (looks, a newcomer's use, the flow end to end), an API, a background job, an email or an export. Trigger on \"check the UI\", \"is this easy to use\", \"test this end to end\", \"does this actually work\", or before reporting a change complete."
---

# QA a finished change

Green tests say nothing about a change as the person who meets it does. Once the change is finished and reviewed, look at it on each surface it has, deliberately, before calling it done. Seeing a problem before its fix, to reproduce it, is another job, not this one.

## Pick the checklists by the change's surface

- A change with several surfaces gets several. Read the matching reference whole; its `-detail.md` holds the full wording of each rule.

- A screen, how it looks (states, viewports, themes, a design): `references/ui.md`.
- A screen, whether a person can use it (a form, flow, link, setting, confirmation): `references/ux.md`.
- A flow across layers (client and server, a write with an effect at the far end), unhappy paths included: `references/e2e.md`.
- An API, a background job, an email or an export: the short checklists below.

- Rules for every surface: see the real thing running, never a stand-in; use realistic data; keep the failure, never adjust the data until it passes; say what you could not check. A QA pass on shipped work ends at the report.

## API

1. Call it the way a consumer does (their client, credentials, a real-shaped body), not through the code in process.
2. Make each status it can answer: success, invalid input, missing or forbidden, not found, the same call twice.
3. Read the body and the stored effect at the far end; call it the old way too (a field missing, an old value).

## Background job

1. Start it the way production starts it, on real-shaped data: many items, one bad item, an empty run.
2. Run it twice, and interrupt it once: the second run must not repeat the effect.
3. Read the effect at the far end, and the log or alert a failure leaves.

## Email

1. Trigger it through the flow that sends it, then open the message that arrived.
2. Read subject, recipient and sender; follow every link; look for a placeholder left unfilled; view it narrow.
3. Check it was sent once, and not at all in the case that must send none.

## Export

1. Produce it the way a person asks, then open the file in the tool people open it with.
2. Compare the row count and totals with the screen or source; check the header and a long or non-Latin value.
3. Try an empty result and a large one.

## Checklist

- [ ] Do not report a change checked until every box that applies is ticked:

- [ ] §QA1 An API was called as its consumer calls it, each status it can answer was made, and the stored effect was read at the far end. (N/A: no API changed)
- [ ] §QA2 An API was also called the way it was before the change; the old answer holds, or the break is named. (N/A: no API changed)
- [ ] §QA3 A job ran as production starts it on real-shaped data with one bad item, ran twice and was interrupted once; the effect and the failure's log were read. (N/A: no job changed)
- [ ] §QA4 An email was triggered through its flow and the arrived message opened: recipient, links, no placeholder, sent once. (N/A: no email changed)
- [ ] §QA5 An export was opened in the tool people use; its counts and totals were compared with the source, with an empty and a large result tried. (N/A: no export changed)
- [ ] §QA6 Each surface the change reaches has its checklist walked and named in the report, with what was not checked.

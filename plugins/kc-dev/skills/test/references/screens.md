# Trying a screen

## Set up

- Start the app with the project's own command, and sign in with its development sign-in. Never use someone's real password.
- When there is a design, open it and list its states before opening the app: each switch both ways, each role, none, one and many, each drawer and dialog.

## Does it look right?

- See each state: loading, empty, error, typical, overflowing, disabled, focused.
- Compare each state with the design, item by item: what is there, order, wording, size, color. Measure what must match exactly.
- Compare each new part with two or three like it in the app: spacing, type, alignment. Where the app has a pattern, the app wins over the design's styling.
- A part that replaces another is measured against it with `compare-versions.mjs`: at rest, required, wrong, disabled, read-only, filled, open, under the pointer and in focus, on each screen that shows it. Give each step a `see` for what should be right by then: 0 differences also means that both can be wrong.
- Click and press real keys in a browser test. Playwright's `fill()` replaces the whole text at once, so it hides faults in the selection and in what each key does.
- Look at phone (390), laptop (1280) and wide (1920) width, and in dark and light when both exist.
- Look for clipped text, overlaps, content under a sticky bar, sideways scrolling, and a background that stops early.

## Can a person use it?

- Reach it from each place a person can, as someone new, and note each spot where you had to stop and think.
- In a form that fills fields in by itself, take detours: change a choice and change it back, edit another field and undo it, clear a filled field. Then do the steps again. The filled values still follow.
- Reach each step in every way a person can: mouse, keyboard, an icon beside it, straight from the step before. A field that takes typing after a click can lose it after a pick. `ways` in `compare-versions.mjs` runs the same steps after each.
- Do each action twice in a row, and once while the page is still loading.
- Clear every field and save. Save a wrong value. The message says what to fix.
- Use a record the new screen could not have made: blank fields, old values, an archived one.
- After each save, visit the other screens that show the same data. They are right without a reload.
- In a form with Save and Discard, change things and discard. Nothing was sent.
- Switch account or workspace on the page. Everything follows.
- Read each confirmation and message against what really happens.
- Use the keyboard alone: focus is visible and every control can be reached.

## Does it work all the way through?

- Follow one action from the click to its last effect: the stored row, the job, the email. A success message is not proof.
- Interrupt it, send it twice quickly, let the session expire, and send what the server refuses.
- Open a link or callback with another record's id. It must be refused.

## Report

- One line per screen: which states and sizes, and what you saw, with a screenshot.
- Each problem with the state it appears in and the steps to see it.
- What you did not check, and why.

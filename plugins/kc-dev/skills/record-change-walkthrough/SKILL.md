---
name: record-change-walkthrough
description: "Record a video of a feature or change working in a web app: title card, captions, highlights and recap in one sharp MP4. Use on \"record a video\", \"make a demo\", \"walkthrough video\", or when a pull request, ticket or release note needs one."
---

# Record a video

- A good video has no hesitation in it. So everything uncertain is settled first, in the browser; then a script plays the steps once, at reading speed. Examples and fixes: `references/detail.md`.

## Steps

1. **Pick what to show.** Read the change for what a person can now see or do. Nothing visible changed: say so and stop.
2. **Check the app runs this change.** The server's checkout and branch are the ones being shown, with the data, settings and sign-in the video needs.
3. **Write the storyboard:** one to four flows, 20 to 40 seconds each, two minutes at most. Each caption says why a step matters, in one sentence of about 15 words. Use made-up data that looks real. Write the narration with it: it drives the viewer through the test, so each step says what to do and then what they should see (`references/detail.md`).
4. **Rehearse** each flow by hand in the session's browser, at the size you will record. Note each element's selector and what shows that a step is finished. Put the data back afterwards.
5. **Write the steps file** (format below, example in `examples/edit-order.json`) and check it:

```bash
node "${CLAUDE_PLUGIN_ROOT}/skills/record-change-walkthrough/scripts/record-video.mjs" steps.json --check
```

6. **Record.** It needs `ffmpeg`, Chrome, and a folder that has Playwright; the project's own is used when run from there. Name the output folder after the change, since the video takes its name:

```bash
node "${CLAUDE_PLUGIN_ROOT}/skills/record-change-walkthrough/scripts/record-video.mjs" steps.json --base-url http://localhost:3000 --out videos/abc-1-order-note
```

7. **Look at it:** `review.png` for the order of things, then every image in `moments/` at full size, the whole frame and not only the marked part. Anything off: fix the steps, put the data back and record again. After three failed recordings, stop and say what keeps failing.
8. **Hand it over:** the file's path, its length, the parts and their times, and each `app error:` line that is a real error. Attach or upload it only where the request or the calling workflow says to.

## The steps file

- Top level: `start` (path), `ready` (selector visible once the page has its data), `title` (`eyebrow`, `heading`, `points`), `steps`, and optionally `device` (`desktop`, `tablet`, `phone`), `before` (steps run unrecorded, to set the scene; no `part`) and `recap` (`heading`, `points`).
- Each step has one action:

| Step | Does |
|---|---|
| `{"open": "/orders"}` | Opens a page; follow it with `see` |
| `{"click": "<selector>"}` | Moves the pointer there and clicks |
| `{"fill": "<selector>", "text": "..."}` | Clears a field and types |
| `{"select": "<selector>", "value": "..."}` | Picks an option of a native select |
| `{"press": "Escape"}` | Presses a key |
| `{"see": "<selector>"}` | Waits until it shows |
| `{"scrollTo": "<selector>"}` | Scrolls to it with the wheel |
| `{"caption": "...", "at": "top"}` | Shows a sentence, at the bottom unless told otherwise, until a step moves on (`see`, `hold` and `highlight` keep it) |
| `{"highlight": "<selector>", "label": "...", "at": "bottom"}` | Marks one thing and dims the rest; the label sits above it unless told otherwise |
| `{"part": "...", "about": "..."}` | A card that opens the next flow |
| `{"hold": 2}` | Waits for the viewer, in seconds; never to wait for the app |

- Selectors are Playwright's, by role and name first: `role=button[name="Save"]`. One that matches two elements stops the recording. So does the browser's own confirm, prompt or alert box, which no video shows.
- A card stays 4 seconds at most, a caption or highlight 5, so a card's heading and points stay under 15 words. Everything fades in and out, and without a `recap` the video fades out at the end.
- The video is narrated: `title`, `recap`, each `part` and each `highlight` carry `"say": "..."`, and so does each action unless the step just before it already says it, naming the control by its label. `--check` refuses the file otherwise, and more than 5 seconds without a voice fails the recording. What is said shows as subtitles low on the screen, above a player's controls, in step with the voice. `--silent` turns both off.
- `theme/theme.json`, when the folder exists, sets the cards' colours, font and logo (`references/detail.md`).

## Checklist

- [ ] The app shown runs the change being shown: its checkout, branch and settings were checked, not assumed.
- [ ] Each flow was rehearsed by hand at the recorded size, and each step waits on something the page shows, never on a fixed time.
- [ ] The device is the one people mainly use the product on, unless the change is about another; a layout change gets a video per layout.
- [ ] One to four flows, two minutes at most, opening on a title card; every caption says why a step matters.
- [ ] Every state was reached through the app's own controls, as a person would.
- [ ] The title card is short enough to take in at a glance.
- [ ] A tester could repeat the check from the narration alone: it says what was wrong, where to go, what to type and press, and what to expect.
- [ ] The recording exited 0: no stretch is silent.
- [ ] Every image in `moments/` was read whole at full size: sharp, nothing covered or cut off, no spinner, dev badge or stale menu.
- [ ] No real person's or customer's details, secret or private address is on screen.
- [ ] The hand-over names the file, its length, the parts' times and any real app error.

# Recording a video: detail

## Planning

- **What a flow is.** One thing a viewer would otherwise try by hand. A setting and the screen it changes are two flows; one dialog is one.
- **Start close to the point.** Open the page by its address, not through menus the video is not about.
- **Say what is missing.** When the change takes something away, highlight what is left and say so: "Only the open order shows".
- **An MP4, never a GIF.** A viewer can't pause or go back in a GIF.
- **The shape of the screen people use.** A product used on laptops is recorded on `desktop`; `phone` is for a change about phones. A layout change gets one video per layout.

## Narration

- The voice is a walkthrough for the person who will test the change, such as QA. They should be able to repeat it without reading anything else. Write it as `say` texts, in this order:

1. **The bug or the gap:** what happened, in the words the screen showed, and why it mattered. for example "Until now, the discount field said nothing when a code had expired, so shoppers paid full price without knowing."
2. **How to check it:** where to go and every action by the label on screen. "Add any item to the basket. In Discount code, type OLD10, then press Apply."
3. **What should happen now,** and what it looked like before. "You should see This code has expired under the field, and the total should not change."

It drives, it does not describe. Each part runs "now do this, click that, and here you should see this":

| Describes | Drives |
|---|---|
| "A guest opens the public link. This page no longer runs the staff lookup." | "Now check the guest's side, which no longer runs the staff lookup. Open the public link in a private window." |
| "Staff preview it." | "Back on the proposal, open the Actions menu and choose Preview." |
| "The total includes the add-on." | "You should see the add-on counted in Estimated Total." |

- A card is a slide in a talk: its heading and points are short hints, and its `say` explains them, in the same order and about the same thing. It is neither the points read out nor something else. The first card carries step 1 this way.
- A `say` on an action is spoken while it happens and covers the actions right after it, so it names each of them. A part's card covers none: it is gone by then. On a `see`, the screen stays until the voice ends.
- Say only what the change does, checked against its ticket and diff.
- Players on GitHub start muted: the subtitles carry the walkthrough then.

## Voice

- Kokoro is used where it is installed, else macOS's `say`, which sounds flat. Both run on the machine, so no text leaves it. `--voice kokoro:af_heart` or `RECORD_VIDEO_VOICE` picks another.
- Kokoro is installed once, about 400 MB, under `~/.local/share/record-video-tts` (or `$RECORD_VIDEO_TTS`). Ask the person first.

```bash
python3 -m venv ~/.local/share/record-video-tts/kokoro && ~/.local/share/record-video-tts/kokoro/bin/pip install kokoro-onnx soundfile
```

- Its model files, `kokoro-v1.0.fp16.onnx` and `voices-v1.0.bin`, come from the `model-files-v1.0` release of `thewh1teagle/kokoro-onnx` and go in `kokoro-models/` there.

## The look

- `theme/theme.json`, beside `scripts/`, replaces any of `card`, `panel`, `soft`, `accent`, `mark`, `dim`, `accentSoft` and `font` (CSS values), and names a `logo`, an SVG file in that folder, for the cards.
- Keep `card` one plain colour: a gradient turns into visible bands once the video is compressed.

## Signing in

- Prefer the project's own development sign-in, done in `before`. Never put a real password in a steps file.
- An app already signed in elsewhere: pass its Playwright storage state with `--storage-state`. It holds session cookies, so keep it out of the repo and delete it afterwards.

## When a recording goes wrong

- **It stops at a step that worked by hand.** Open `failure.png`: it is what the recorder saw. The usual causes are a changed label, a selector that matches two elements, or a list still loading. Add a `see` for what the step needs.
- **A narrow layout has other names.** Phone and tablet hide and rename controls, so take their selectors at that size. They are sizes only: the browser has no touch.
- **It starts signed out.** The recorder uses its own browser, so nothing from the rehearsal carries over.
- **A page remembers a view, a filter or a collapsed panel.** Set it in `before`.
- **A caption covers the point.** Put it at the top; messages that slide in often use the bottom.
- **The highlight marks the wrong place.** It is drawn once: when the page still moves under it, add a `see` for the settled state first.
- **No Playwright in the project.** Pass `--playwright-from` with a folder that has it. Installing it there is the person's choice.
- **The app rebuilt halfway.** Change no code between the rehearsal and the recording.

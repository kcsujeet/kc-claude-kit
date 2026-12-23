# Recording a video: detail

## Planning

- **What a flow is.** One thing a viewer would otherwise try by hand. A setting and the screen it changes are two flows; one dialog is one.
- **Start close to the point.** Open the page by its address, not through menus the video is not about.
- **Say what is missing.** When the change takes something away, highlight what is left and say so: "Only the open order shows".
- **An MP4, never a GIF.** A viewer can't pause or go back in a GIF.
- **The shape of the screen people use.** A product used on laptops is recorded on `desktop`; `phone` is for a change about phones. A layout change gets one video per layout.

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

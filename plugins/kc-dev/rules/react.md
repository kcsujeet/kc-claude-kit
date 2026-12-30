---
paths:
  - "**/*.{tsx,jsx}"
---
# React

- Read the parent component first. Each piece of state has one owner: the nearest component that holds all its readers.
- Do not pass a prop through components that only hand it on; let the child read it, or use the form or context.
- A shared component takes props or slots that override its defaults, never a flag for one caller's feature.
- Keep reads and writes in separate hooks, in the shape of the sibling hooks. No raw `fetch`, `useQuery` or `useMutation` in a component.
- Fetch where the data is used. Let the server filter; ask only for what the screen shows.
- After a write, update the narrowest cache entry it changed; refetch only when that is not possible. Query keys include the tenant, user and language the answer depends on.
- Take loading and error flags from the library call, not from a state set by hand.
- The form holds the form's values: no `useState` copy, no write before Save, no hand-written check the validation library has.
- A field's "changed" flag also turns on for a value the code filled in. To know that the person typed it, keep the last value the code filled in and compare. Decide what an emptied field means: a required one is filled in again.
- Put a watched field in the smallest component that shows it.
- Compute from state during render. An effect is for syncing with something outside React.
- `useMemo` and `useCallback` need a reason. Hook dependencies are not made new on each render.
- Keys are stable ids, never the index of a list that can change.
- Markup used twice becomes a component with props, not a function that returns JSX. One exported component per file.
- While a new answer loads, the rows and buttons on screen belong to the last one: disable them or mark them as old. Guard every way into an action (button, key, retry, scroll).
- Show an empty state that reads as empty, and check the layout at phone, tablet and desktop width.
- On React 19 and later, `ref` is a plain prop: no new `forwardRef`.
- Virtualize a long list, and give an image its size before it loads.

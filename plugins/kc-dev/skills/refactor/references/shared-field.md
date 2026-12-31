# Example: a shared search-and-pick field

One field was used by over a hundred others to pick a person, an account or a filter value. It had been fixed 18 times in two years, and the same kinds of bug kept coming back.

## What the history showed

| Kind of bug | Past fixes |
|---|---|
| The search showed the wrong rows | 4 |
| The pick was not shown, or the wrong value went out | 4 |
| A pick or the typing was lost | 3 |
| It crashed | 3 |
| The list flickered | 2 |
| Records were left out | 2 |

- They shared a cause: the field kept its own copy of what was typed, what was picked and what was listed, and the three drifted apart. One place for each fixed most of them at once.

## What got simpler

- **One way in:** a starting value, a default value and a value became one value.
- **Names:** `value` and `values`, for the pick and the list, became `value` and `options`.
- **Types:** the caller gets the picked record itself, typed, and no longer searches the list for it. The fields built on it list their few props plainly, not as another type with parts removed.
- **Fewer parts:** two effects that copied state, and a helper that tracked the pick, had nothing left to do.

## How it was proven

- 45,000 random sequences on both versions, then 42 forms and 107 fields walked in the app, old against new.
- 28 of 29 saved forms sent the same data. The other one was different on purpose.
- It fixed 10 bugs, each with a screenshot of both versions. Nobody had reported most of them.
- It went out behind a switch, with the old version kept beside it.

## What was missed the first time

- The first try-out covered 7 of 22 changed fields. The full one found a bug in a pair of options no test combined: a caller's own filter with a server search.
- One goal, simpler types on the fields built on it, was forgotten until the person asked. Write the goals down.
- One "bug" existed only in a component test. No screen could show it, so it came off the list.
- Its neighbours were compared only in a second look, by measuring every state, 101 screens and every filter. That found nothing worse. A date field rebuilt the same week had been called tested too, and it still had ten faults: a cursor, an icon, a width its callers had relied on. Measuring it against the old one found them.
- Typing after a pick was added to the old name, so nothing was found. The comparison showed it and it was let pass, because the old field did the same. It was a fault of the new one too, and it was fixed there.
- A second reviewer found that rows of the last search could still be picked while the next one loaded.

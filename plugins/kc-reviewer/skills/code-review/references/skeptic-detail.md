# Skeptic detail

The wording behind each box of `${CLAUDE_PLUGIN_ROOT}/agents/skeptic.md`. Read the section of each box before answering it.

### §SK1. Every unit gets an answer

- `skeptic-units.sh list` is built for recall: it lists every file the diff adds, every declaration an added line makes (in any layer: a component, a hook, a job, a constant, a test, a config key), every existing type or function that grew and every existing file the change touches or a new line imports. A loose match costs one `keep:` line; a unit left off the list is a question never asked. Examples it catches: a one-expression helper in a file of its own; a component file that also exports a constant and a second component; a folder holding one file; a poll added beside one that already refreshes the same data.
- `keep:` answers the questions of the unit's kind, each as `<label>: <answer>` joined by `; `: a new unit, `needed:` and `exists:` (the search, with its hit count); a new file also `home:` and `scale:`; `grew` and `touched`, `shared owner:`; `orphan`, `needed:`. An answer is three or more real words, and a stock reason ("used by several callers", "holds shared knowledge") counts as none: it is what a helper kept without a question sounds like. `keep: fine` says the unit was not questioned, and `skeptic-units.sh check` refuses it.
- A helper that fails needed (nothing breaks when it is inlined), a needed copy that fails home (a URL-query helper kept in a feature folder though it is about URL handling), and a helper in the right folder that fails scale (one file per function: a hundred helpers would be a hundred files) are three different findings.

### §SK2. Needed, and not already there

#### Reuse over reinvention (moved from simplicity)

- **Search before writing, not only in review.** Whoever writes a helper, check, type, state flag, message or component searches for what already provides it first, in this order: what the library or component already called returns or offers (a query's fetching and pending flags, a form library's option that keeps values in step with the server, a component's own header or divider, a hook that builds a label), then the project's shared code, then data already in state. The review searches again; a reuse found only in review cost a round. Examples: a refetching flag kept in state beside a query that already reports it; a form type restating the record it edits; a message the locale tree already holds in another case; an option added for a caller that never passes it.

- **A library import the repo already wraps.** When the project reaches a library through a module of its own (a shared input over the UI kit's, a client instance over the HTTP library, a date helper over the date library), new code imports the wrapper, not the library: the wrapper carries the project's defaults (theme, auth headers, locale), and a raw import silently drops them. The repo's own use shows the wrapper, whether or not a lint rule lists it: a module other files import that imports the name itself, named for it (`Switch.tsx` for `Switch`, found even when many files already import the raw one) or among the few files importing it directly (`http.ts` for the HTTP library). `wrapped-imports.sh` lists each such import the diff adds.

- Before accepting a new component, util, hook, or type, grep for it. Most target repos are large enough that most domain primitives already exist somewhere.

- When you spot a candidate for duplication, run two greps before flagging: one for the symbol name, one for keywords describing the behavior. If the existing thing is close but not quite right, suggest extending it — a variant, a new prop — rather than letting the new copy stand.

##### Assume the capability already exists — exhaust the search before hand-rolling

- This is the general form of the rule above. The default assumption for any new code is **"this probably already exists,"** not "I'll build it." The failure mode is concluding *"there's no built-in way to do this, so I'll implement it"* without actually looking — and the hand-rolled version then drifts from the existing thing's styling, behavior, spacing, and edge-case handling. Reaching for a fresh implementation is the **last** step, taken only after the search comes up empty.

- "Already exists" spans every layer — check all of them before writing new code:

- **A prop or slot on the component you're already using.** Before rendering an element *next to* a shared component, check its props/type definitions for one that produces it (e.g. `helperText`, `label`, `error`, adornments, `placeholder`, icon/empty-state slots). Illustrative, not exhaustive.
- **A shared hook or util** already present in the codebase for this exact concern.
- **An existing component or a variant of one** — extend it (`variant`/`size`/prop) rather than inlining styles.
- **Data already in a store or in state already fetched on the page** — filter or derive it client-side rather than adding a redundant endpoint or a new piece of state.

- **Hook-reuse camouflages component-reuse.** A component can *look* compliant because it reuses a shared hook, while still reinventing a shared component that already wraps that same hook. When a component assembles a shared values hook (`useXValues`) + a generic input (a select/autocomplete/picker primitive) + option/filter wiring, that assembled trio is usually already packaged as a shared component (e.g. `<XPicker>` = `useXValues` + the generic input + scoping/filtering). "It uses the shared hook" is NOT enough — grep for a shared component that composes the same hook and prefer it, expressing the delta through its props (an exclude list, a disabled predicate, a query filter) instead of re-hand-assembling.

```tsx
// Flag: hand-assembles what <XPicker> already packages, even though useXValues is "reused"
const { options } = useXValues({ type: X, scopeId })
const available = options.filter((o) => !selectedIds.includes(o.value))
<GenericAutocomplete multiple name="x_ids" values={available} />

// Prefer: the shared component composes useXValues + the generic input; pass the delta as props
<XPicker multiple name="x_ids" excludeIds={selectedIds} />
```

- When flagging, grep the target repo for the shared component's path and cite it — note that hook-level reuse does not exempt the finding.

- Concrete instance (the recurring one): a sibling element hand-rendering a field's helper text, with manual padding to approximate alignment —

```tsx
<SomeField name="x" label={label} />
<Typography sx={{ color: 'text.secondary', fontSize: 11, pl: 1 }} variant="caption">{helper}</Typography>
```

- — when the field already takes the prop and renders it correctly (right layout/alignment, and it yields to the validation error when invalid):

```tsx
<SomeField name="x" label={label} helperText={helper} />
```

- When flagging: grep for the existing thing (the component's prop types, the hook, the store) and cite it, then flag the hand-rolled version. Don't flag if a genuine search confirms nothing fits.

- **Search by shape, not only by name.** A duplicate usually has a different name, so a name grep alone misses it:

- For a new **type**, grep for its field set (two or three of its distinctive field names together), not its name. A second interface with the same fields is the duplicate.
- For a new **component**, grep for its core props and its distinctive markup (the primitive it renders, the prop combination it takes). A near-copy of an existing component rarely shares its name.
- For a new **helper**, grep for the calls it makes and the keywords of what it computes.

- **Checklist wording (moved from SKILL.md):** Assume-it-exists: any new hand-rolled capability was checked against a prop/slot on the component already in use, a shared hook/util, a component variant, and data already in state/store, in that order, before being written; a component that only reuses a shared *hook* is still checked against a shared *component* that composes that same hook; a new type was grepped by its field set and a new component by its core props and markup, not only by name. (N/A: nothing hand-rolled in the diff)

#### A helper earns its place by the knowledge it carries (moved from simplicity)

- A new util, hook or small component is worth its indirection when it holds something its callers should not have to know, whatever its length: an API call, a data format or conversion, a domain rule, several steps in a fixed order. Wide use does not: code whose meaning is plain on sight stays inline at two callers or twenty:

```ts
// Not a finding at two call sites: the line says what it does
const widget = widgets.find((item) => item.id === widgetId)

// Earns a helper even with one caller: it holds a format the call site should not know
const toWidgetSlug = (name: string) => name.trim().toLowerCase().replace(/\s+/g, '-')
```

- A conversion earns a helper only when the helper is where the conversion lives. When the body is one call to something that already exists, applied to a field of the argument, the knowledge is in the function being called and the helper adds only a name, and a new import at every call site:

```ts
// Flag: the conversion is toNumber's; this only renames it
const toWidgetId = (widget: Pick<Widget, 'id'>) => toNumber(widget.id)

// Prefer: write it where it's used, the way the rest of the repo does
selectedIds.includes(Number(widget.id))
```

- Before accepting one, grep how the repo already writes the same expression. When most call sites write it inline, so does this one.

- A finding that proposes a helper for a plain expression is itself a miss, under any topic. The naming topic's §N3 applies the same test to repeated predicates, and clarity §C12 to helpers that only restate their body.

- **Checklist wording (moved from SKILL.md):** A helper earns its place: every new or proposed helper (util, hook, small component) carries knowledge its callers should not hold (an API call, a data format or conversion, a domain rule, several steps). A helper around one plain expression FAILS at any caller count (clarity §C12's `thin-wrappers.sh` lists them), and so does a finding that proposes one. So does a helper whose body is one call to an existing function or built-in on a field of its argument (`toWidgetId = (widget) => toNumber(widget.id)`): the called function already holds the knowledge, and a comment calling it a conversion doesn't change that. The evidence shows how the repo writes the same expression elsewhere. (N/A: no helper added or proposed)

### §SK7. Shared owner, and what the change touched is left no worse

- **Shared owner.** For each `grew` or `touched` unit ask: does this change make up for something a shared piece it uses is missing (a component, class, module, service, helper, base type or library wrapper)? If so the finding is `move`: fix it in the shared piece, so every user of it gets the fix. Examples: an empty state patched in one search form while the shared dropdown lacks it; a nil check added in one caller of a shared service; a date format fixed in one caller of a shared formatter. Answer `shared owner:` with what you read in the shared piece and how many other users it has.

- An existing unit that grows for one caller's case is reshaped instead: the caller passes an override or composes the shared piece, or the state moves to the component that owns its readers. `unit-surface-growth.sh` lists a member added to an existing props or options type and a parameter added to an existing function (`grew` lines); each gets keep or a finding.
- `touched-units.sh` lists each changed file and each existing file a new line imports, so a new caller of a messy helper lists the helper. Mess beside the change (dead code, a block repeated five times next to the new one) is a finding to clean in this change.
- Examples: a shared button that took one more flag for one screen, passed down through four components; a spec file whose new cases were tidy while the old ones beside them repeated the same request five times.
- Examples of a shared unit grown or avoided for one caller: a fallback changed in a shared link component for one page, which changed eleven other screens; a sticky header added to one form through props though fifty callers of the shared form would gain from it; a picker built as a local util beside a shared autocomplete that already exists. Ask how many callers the shared unit has and whether they should all get the change, or the shared one is already there to reuse.

### §SK4. It belongs where it is

- **Home and scale for a new file.** The folder follows the subject, not the first caller: a helper about URL handling lives with URL handling, not in the folder of the feature that wrote it first. Scale: when a second sibling arrives (a second helper of the same subject), where does it go? Group by subject (one module for URL helpers); a file per function does not survive the hundredth.

- Ask of each unit whose job it is. A component file exports its component; a constant or a second component it also exports is a question: does it belong in its own file, in a constants file beside the unit that owns the job, or in that owner? Every importer needs a reason to depend on the location: an import from a parent's file, or from an unrelated unit's constants, is a smell.
- Asked of fixes too. When a fix moves something, the new home is chosen by who owns it and who uses it, the way a person writing it by hand would place it, never to make a finding go away. Example: a read-only props constant moved into a field component's constants file the field never uses, while its two callers import it from there.
- More examples: a helper with a second user left in the first user's file; a helper moved along with its neighbours though only one screen uses it (move by consumer, one symbol at a time, after grepping its importers).

### §SK5. No author's notes

- The author's notes argue for the units: a PR description, commit messages, a shape file, `fixes.txt`, a hand-off. Read them and the doubt is gone before it starts. Judge from the diff and the repo; when a unit's reason can only come from the notes, the finding asks the author for it.

### Moved to the simplicity topic

- The simplest form (formerly the simplest-form box) of a unit, and whether one caller uses a prop or parameter, are graded by the simplicity reviewer: it answers `simplest`, `one caller` and `built-in` for each unit `skeptic-units.sh list` prints (`skeptic-units.sh check-simplicity`). The skeptic keeps whether a unit should exist and where it lives.

### §SK8. Orphans

- `orphan-units.sh` (run by `skeptic-units.sh list`) takes each import line the diff removes and checks whether the module it named still has an importer other than its own test. A module with none is an `orphan` unit: delete it (a finding), or name who still imports it. Entry points a framework loads by path (pages, routes, layouts) are exempt. Example: a corner-radius constant and its test left behind when the last component using it dropped the import.

### §SK9. The job, and the wheel

- **JOB:** is what the whole diff does in plain words, written from the code alone (no identifiers, paths or file names, so it does not borrow the author's framing). Example: "narrows the list of emails to one email by its id" for a diff that adds an id filter to a list endpoint.
- **WHEEL:** asks the one question no unit-by-unit check asks: does something in the repo or its libraries already do this job? `wheel-leads.sh` gives starting points (the routes for each touched resource, files with similar names, the project's libraries) and never limits the search. Search with your own judgment: an endpoint that already returns the thing, a library function, a component of the UI library. Write each search as `- searched <what>: <hit count>, <a verdict per hit>`. A real hit is a `reuse` finding naming its path; a genuinely new job passes with searches that found nothing.
- Examples: an id filter added to a list endpoint when the show endpoint already returns one record; a date helper written beside a date library the project already installs; a modal component written when the UI library has one.

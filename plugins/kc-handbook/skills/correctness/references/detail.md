# Correctness: examples and edge cases per box

Bug rules for the diff under review. Covers eight independent failure modes: logic that computes the wrong thing, inputs the code does not handle, data that is not the shape its type claims, a fix the repo already made being undone, a submitted value that does not have the effect the user meant, a new reference that closes a load cycle, a count that disagrees with its list, a value whose readers still expect its old meaning, and code that still picks "the" one record after one became many.

- **Every finding is verified before it is reported.** Open the actual file at the actual line at the head SHA (`git show <sha>:<path>`) and confirm the bug exists there; a finding from a hunk alone, or from another agent's summary, is not verified. **A claim about library or platform behavior** (a date library, a recurrence library, React, `Intl`, a CSS framework, a remote API) **cites the documentation fetched or the installed source read this session**, inline in the finding. Cached knowledge drifts between versions.

### §B1. Logic

- [ ] Walk each changed condition, loop and state update, and ask what it computes, not what it was meant to compute:

- **Off-by-one:** `<` against `<=`, `length` against `length - 1`, an exclusive end treated as inclusive, a loop that skips the first or last item.
- **Wrong operator:** `&&` where `||` was meant, `=` or `==` where `===` was meant, `??` where `||` was meant (or the reverse, when `0` or `''` is a real value).
- **Inverted condition:** a negation that flips the branch, an early return guarding the wrong case.
- **Stale state or closure:** an effect, callback, timer or event handler that captured a value and keeps reading it after it changed; a state update computed from the previous render's value where the functional form was needed.
- **Wrong dependency array:** a value the body reads is missing, so the effect or memo runs against a stale value; or a listed value is a new object every render, so it runs every time.
- **A memoized value read after a write:** a value cached on first read (`@total ||= items.sum(&:price)`, `useMemo`, a cached getter, a module-level cache) and read again later in the same object, request or render after a write that changes its inputs returns the old value. Examples: an order's `@total ||=` read once to check a limit, then again after a line was added, to charge; a `useMemo` whose input was mutated in place, so its dependency stayed the same; a getter caching "the latest message" read again after a reply was saved. Reset or recompute the value after the write, or don't memoize it.

- **Checklist wording (moved from SKILL.md):** Logic: no off-by-one, wrong operator, inverted condition, stale state or closure (an effect, callback or handler reading a value captured before it changed, or a memoized value such as `@x ||=`, `useMemo` or a cached getter read after a write that changes it), or wrong dependency array (a value the body reads is missing, or a listed value changes every render). (N/A: the diff adds or changes no condition, loop, index or range arithmetic, state update, closure, or dependency array)

### §B2. Edge cases

- For each changed path, feed it the inputs the feature was not built around: an empty array or string, `null` and `undefined`, `0`, a negative number, the first and last item, a value exactly at a limit. A path that throws, renders nothing useful, or computes a wrong result for one of them is a finding.

- **Content people write.** Code that finds, parses or rewrites what a person composed meets every shape they can compose, not the one in the ticket. Before reviewing it, list the shapes: plain text, line breaks inside one block, several blocks, inline formatting or a link set right against other words, images (beside text and on their own), tables, blank lines, empty, and none at all. Run each through every path that moves the content (insert it, replace it, remove it, replace it back) and check what is left. A shop's order email swapped one store's footer for another by finding the old footer by its words. Review checked the reported case each round (plain text, then line breaks, then bold next to a comma) and walked each fix only against that case, so a footer with a logo, a logo-only footer and a store with no footer all failed only in the fifth round: an image has no words to find, and a missing footer leaves nothing to replace. The list finds all of them in one pass. It also catches an address parser given a second line, a mention parser given a name inside a link, and a cleaner that strips markup from a pasted table. A pattern that decides whether text is markup is tested on the near-misses too: an address in angle brackets (`<b@shop.com>`), an abbreviation (`<i.e. note>`) and a hyphenated word (`<u-turn>`) are not tags, and a pattern that eats them deletes what the person typed; and on a long run of its opening character, since `<[^>]*>` backtracks quadratically on `'<'.repeat(n)`, so a long paste freezes the page. A conversion (rich text to plain text and back) keeps what was typed: collapsing blank lines or trimming spaces rewrites the person's text. When each round finds a new shape the same code misses, the approach is the finding (question the approach first).

- **Lifecycle states.** A record is rarely just present or absent: it can be deactivated, archived, deleted, disconnected or expired, and each new list, picker, count, badge and export decides what to do with each. Name each state the record can be in (read the model, not the happy path) and say, per surface, whether such records show, show marked, or stay out; a surface that silently includes them is the finding. Examples: deactivated users in a new settings list of teammates; archived products in a new sales report; expired access tokens in an admin list; a disconnected integration still offered in a picker.

- **First use.** Code written while looking at a populated screen is untested on the first time: the first message in a thread, the first item in an empty list, the first record with no previous one to compare with, the first login, a total over no rows. A new path that reads "the latest", "the previous" or "the existing" one has a line for when there is none, and the evidence names the empty-history input it ran. Examples: a reply composer that quotes the previous message in a thread of one; a balance chart that diffs against last month for a customer whose first month this is; an upload step that appends to a manifest that does not exist yet.

- **Timezone.** When the app configures a time zone, a date formatted or parsed without it follows the machine's zone. `Intl.DateTimeFormat` without a `timeZone` option, or a string with no offset parsed by `new Date()`, is the common shape. Grep the repo for how it configures the zone before flagging, and cite it.

- **Checklist wording (moved from SKILL.md):** Edge cases: every added or changed path handles empty collections, null/undefined, zero, and boundary values (first, last, exactly at a limit), the first-time path with no history yet (the first message, an empty list, no previous record to read, stated with the input it ran), every list, picker, count, badge and export it adds handles each lifecycle state a record can be in (deactivated, archived, deleted, disconnected, expired) and the evidence says for each whether the record shows, shows marked, or stays out, every path that finds, parses or rewrites content people write was run with every shape on the §B2 list through insert, replace, remove and back (a pattern that decides what is markup also on near-misses such as `<b@shop.com>` and on a long run of its opening character, and a conversion keeping blank lines), and every date or time the diff formats or parses uses the configured timezone rather than the machine's. (N/A: the diff changes no path that takes input, and formats or parses no date or time)

### §B3. Data shape

- [ ] Check the declared type of every value that crosses a boundary against what actually arrives: the API contract, the props a caller passes, what storage returns, what a URL or form field holds (always a string). Drift between the contract and the type, an `as` cast that asserts the expected shape instead of checking it, and `any` carrying a wrong type through are findings here when the runtime value can differ from the type. State the mismatch: what the type says, what arrives, and where.

- Records older code wrote can lack a key the current code always writes; that is §B16's "written by an older version" state, checked against the server's schema or a sample of real rows, not the type.

- **A unit reused from a new caller.** A component, hook or function written for one caller often depends on a cleanup that caller does before handing data over (a default, a parse, a filter). A new caller that passes the raw response skips it, and the type, written for the cleaned data, doesn't say so. List the unit's callers and what each does to the data first; the new caller does the same, or the unit does it itself. Examples: a price breakdown built for a settings screen that fills missing prices, reused on a saved order whose older rows lack one, so the total came out as NaN; a date picker fed an ISO string where its first caller passed a `Date`; a list component reused on an endpoint that, unlike the first, returns archived rows.

- **Checklist wording (moved from SKILL.md):** Data shape: values crossing a boundary (an API response, props, storage, a URL or form value) match their declared type at runtime. A cast or `any` that lets a real mismatch through is a finding here; the syntax of the escape hatch itself is clarity §C17. When the diff passes data to an existing unit from a new caller, the evidence names the unit's other callers and what each does to the data first (defaults, normalization, parsing); a step the new caller skips FAILS. (N/A: no value crosses a boundary and no existing unit gets a new caller in the diff)

### §B4. Regression

- [ ] Do not trust the PR description for this box; check the history. For every symbol the diff changes, search the changelog, the repo's dev logs if it keeps them, and `git log -S <symbol> --oneline` for an earlier fix to the same code. When one exists, read it and confirm the diff does not undo it (a guard removed, a boundary rule reverted, a workaround deleted without the cause being fixed). The evidence names the sources searched and the commits found, or `no prior fix found` with the search stated.

- **A step that combines work.** A merge, rebase, conflict resolution, squash, cherry-pick, regeneration or file copy is a place work gets lost quietly, and a clean finish proves nothing about it: the tool picked one side and said nothing. For each file both sides touched, list what each side changed there (`git log <base>..<side> -- <file>`, and for a merge `git diff <parent> <merge> -- <file>` against each parent) and confirm each survives in the result. Examples: a branch cut before another change merged, whose stale copy of a file was kept in the merge and undid that change; a rebase that dropped one hunk of a conflicted file; regenerated client code overwriting hand edits made to it.

- **Checklist wording (moved from SKILL.md):** Regression: the diff does not reintroduce a bug the repo already fixed. The changelog, the dev logs (when the repo keeps them) and `git log -S <symbol>` were checked for every touched symbol, and the evidence names what was searched. A step that combines work (a merge, rebase, conflict resolution, squash, cherry-pick, generated code, a copy of a file from another branch) keeps every side: for each file both sides touched, the evidence names what each side changed there and confirms each change survived in the result, not only that the step finished cleanly; a side's change that is gone FAILS. (N/A: the diff only adds new files, touches no existing symbol and combines no work)

### §B5. Every submitted value lands as intended

- A schema that accepts the right inputs is half the job. What matters is what each value becomes by the time the receiver saves it, and whether that is what the user meant. Walk every field the change sends, in every state the user can leave it in (set, changed, cleared, left alone, invalid), through three steps:

1. **The transform.** What does the form or schema output? A helper can quietly turn `''`, `null` or unparseable text into `undefined`.
2. **The payload.** What goes over the wire? `JSON.stringify` drops `undefined` keys, and on a PATCH a missing key usually means "no change".
3. **The receiver.** What does the endpoint do with it? Read its parsing, the keys it accepts, and its validations and callbacks; `''` may become `null`, which a numeric validation then rejects.

- Illustrations of values that fail along the way, not a complete list:

- Clearing a field sends nothing on a PATCH, so the old value silently stays.
- `''` or `null` fails a validation, so the save errors instead of clearing.
- A key the receiver does not accept is ignored.
- A number sent as a string, a date without its offset, or a `0` the receiver reads as "unset".

- When the effect is not plain from the code, run it: call the receiver's parser and validation with each state and record what comes back. The tests follow the same states (testing §T7).

- **Checklist wording (moved from SKILL.md):** Every submitted value lands as intended: for each field the diff sends (a form, a request built from user input), the evidence traces it from the input, through the transform and the payload, to the receiver's handling (its parsing, the keys it accepts, its validations), for each state the user can leave it in: set, changed, cleared, left alone, invalid. Each state arrives in a shape the receiver accepts and has the effect the user expects. A field with no trace FAILS by default. The receiving code was read (in this repo or the backend's), and run when its effect is not plain from the code. (N/A: the diff sends no user-entered value)

### §B6. A new reference does not close a load cycle

- A reference between two modules is harmless until it closes a loop. Inside a loop, the language has to finish defining one module before it can define the next, so one of them is defined while something it depends on is still half-built. Most code tolerates that, because nothing is read until later. Code that does work at definition time does not:

- A subclass that copies its parent's declared fields, attributes or callbacks when it is defined gets whatever the parent had declared so far, which can be nothing.
- A registry or plugin list that a module adds itself to on load may be read before the module has loaded.
- Class-level configuration that reads another class's constants or settings may read them before they are set.

- None of these raises an error. The module loads, the output is quietly missing fields, and the failure shows up only where that output is used. It can also depend on load order, so it can pass in development and tests and break in production, or the reverse.

- **How to check.** For each new reference from A to B, open B and follow its references (and those of the classes it inherits from or includes) until they end or come back to A. Record the path. When they come back, look for definition-time work in every module on the path. If there is any, the reference must be lazy: most libraries accept a block, a proc, a string class name, or a deferred import that resolves on first use. When the fix is not plain, load the modules in the order production does (eager loading, a production build) and inspect the definition-time result directly: list the subclass's fields and compare them with the parent's.

- Example: a shop's base serializer for catalog items declares a relationship to the translation serializer, and the translation serializer references the store serializer. A change adds a reference from the store serializer to the storefront serializer, which references the product serializer, a subclass of the catalog base. At boot, loading the catalog base pulls in that whole chain before the base has declared its fields, so the product serializer copies an empty list. Every product response then ships with no fields and no error, and every request test still passed, because each one checked only the status (testing §T8).

- **Checklist wording (moved from SKILL.md):** A new reference does not close a load cycle: for each reference the diff adds from one module or class to another (an import, a require, a constant, a serializer or association that names another class), the evidence follows that class's own references back and states whether they lead to the first one. When they close a loop and any module in it does work at definition time (inheritance that copies the parent's declarations, a registry, class-level configuration, a decorator), the box FAILS unless the reference is lazy (a block, a proc, a string name or a deferred import that resolves on first use). A cycle with no definition-time work is clarity §C14. (N/A: the diff adds no reference between modules)


### §B7. A count uses the same filter as its list

- A count shown beside a list is read as "how many of these there are". When the list hides archived or deleted rows and the count does not, the two disagree, and the count grows with every item ever archived. Compare the count's query with the list's: the same owner, the same soft-delete or archive condition, the same visibility rule. When the list's filter lives in a model method or scope, the count reuses it.

- **Checklist wording (moved from SKILL.md):** A count uses the same filter as its list: every count, total or summary the diff adds or changes is computed with the same conditions as the list it summarises (soft-deleted, archived, inactive, other-tenant rows excluded alike), and the evidence names both queries. (N/A: the diff adds or changes no count, total or summary)

### §B8. Every use of a changed thing still works

- A change is reviewed where it was made, and its damage lands where the changed thing is used: a function that now takes cents while a caller in an untouched file still passes dollars, a prop removed while another screen still passes it, a column renamed while a report still selects it. A reviewer who searches for those uses finds some; one handed the list finds all of them, so the caller gives the reviewer `trace-uses.sh`'s list and the reviewer judges each item. A change that makes a value mean something new (a storefront's page now takes the storefront's own id where it used to take the shop's, a field that held one id now holds another kind) updates the code it is working on, while every other reader keeps sending the value where the old meaning is expected. Nothing fails loudly: the lookup finds nothing, and the screen shows its empty or signed-out state. Grep every reader of the value, including ones the diff never touched, and confirm each one now gets what it needs, or derive the old meaning from the new where it is still needed.

- **Checklist wording (moved from SKILL.md):** Every use of a changed thing still works: each use the dispatch's uses list holds (`trace-uses.sh`: every use of each function, hook, component, helper, service, field, prop, route or column the diff changes, files the diff doesn't touch included) gets one verdict, breaks, behaviour changes or fine, with the reason, and the evidence says `uses: <n> listed, <n> judged`, the counts equal. A use that breaks, or whose behaviour changes in a way its caller doesn't expect, FAILS, citing the use's `file:line`; a listed test that failed is a finding too. With no list given, the evidence lists every reader of what changed, found by grep, the same way. A count that differs from the list FAILS like a sampled sweep. **What else does this the same way?** `trace-uses.sh` also lists each removed or changed line (whitespace, quotes and a trailing comma ignored) that another file outside the diff still holds, as a `(line, ...)` block, skipping lines with more than about 20 copies (idioms), one-word literals such as `0`, `true` or `''`, and test-only copies. Each copy gets a verdict: fix it too, or leave it with a reason. Examples: a viewport height changed in one style and left in four more pages; a hard-coded timeout; a URL prefix; a retry count. (N/A: the diff changes nothing another file or repo uses)

### §B9. A claim about a value comes from all its writers

- A class body rarely shows every write. An included module can set a field in a `before_create` callback, a factory or seed can fill it, and a database default can apply on insert. A spec once blamed a flaky tie on a `position` column "always blank", read off the model and its factory; an included ordering concern numbered positions within each parent group, so rows from two groups both sat at position 0, and the real cause was that tie. Grep for the field's name across the model's included modules, the callbacks they register, factories, seeds and migrations before writing down what it holds.

- **Every place a claim is written, every return that produces the value.** The claim can sit in a comment, a commit message, a test's reasoning, an LLM prompt, UI copy or docs, and each is checked the same way. When the value comes from a function rather than a column, read every return of that function, early returns and fallbacks included. A prompt telling a model "the order's notes are always in English", while one branch of the code building those notes returns the customer's raw text, is the same finding as a wrong comment; so is help text promising "a refund always goes back to the card" while one return path issues store credit.

- **Checklist wording (moved from SKILL.md):** A claim about a value's contents, in a comment, a commit message, a test's reasoning, an LLM prompt, UI copy or docs ("positions are blank", "this is the only writer"), was checked against every writer (the class body, each included module or concern and its callbacks, factories and seeds) and every return of the code that produces the value. One that read only the visible class body, or only one return, FAILS. (N/A: the diff states nothing about what a value holds)

### §B10. A fix covers its whole class

- A bug report names one symptom; the cause usually has siblings. A flaky ordering was fixed in the job that picked a row, while a test written the same day picked its expected row with the same tied query and stayed flaky for weeks. The fix's own description named the cause, so the sweep was one grep away. Write the cause as a pattern (`stages.first` over a per-group position), grep for it in code and tests, and give each hit a verdict in the PR. When diagnosing a later failure, read the earlier fix's description first (§B4): it may already explain the cause.

- **The same bug elsewhere is never out of scope.** A place found by the search is fixed here or is shown not to have the bug. Name the cause by what broke, not by the one kind of place it was seen in: a price field read before tax on the product page is also wrong in the receipt email, the export and the refund job, though none of them is a page. A reviewer who found the other places and wrote "a different component, not in scope" left them for the next reader to report.

- **Checklist wording (moved from SKILL.md):** A fix covers its whole class: when the diff fixes a bug, the evidence names its cause as a searchable pattern, the grep that was run for it across code and tests, and a verdict per hit (fixed here, or safe and why; never set aside as out of scope). A fix with no such sweep FAILS. (N/A: the diff fixes no bug)

### §B11. A client mirror of a server calculation reads the server's inputs

- A checkout shows the discounted price before the server charges it, so the client repeats the server's math. When the two read their inputs from different records, they agree only while those records agree. A discount rate moved from each storefront to a shop-wide settings row: the server read the row, the client still read the storefront, and a shop that deleted its last storefront showed full price while the server charged the discounted one, so payment failed. Put the server's read and the client's read side by side, and when a setting moves, move every reader (§B8).

- **Checklist wording (moved from SKILL.md):** A client that mirrors a server calculation (a price, a total, a balance it shows before the server charges it) reads each input from the record the server reads, and the evidence names the server code and the client read side by side. An input read from a different record that holds the same value only some of the time (a copy, a legacy column, a record that can be deleted) FAILS. (N/A: the diff mirrors no server calculation)

### §B12. A list shows only what the viewer can open

- A page that lists items, each behind its own access check, is safe only when the list applies that check too. Guarding the list as a whole (any signed-in customer may open it) still shows every item, and the viewer then gets turned away by the ones they can't open, after learning they exist. Filter the list on the server with the same rule the item's page applies, and test it with a viewer who can open some items and not others.

- **Checklist wording (moved from SKILL.md):** A list shows only what the viewer can open: when each listed item has its own access check (its page turns some viewers away), the list applies the same check, server-side, and the evidence names both. A list guarded only as a whole, whose items then refuse the viewer, FAILS. (N/A: no list of items with their own access check)

### §B13. When one becomes many, nothing picks "the" one

- A shop had one store, so code reached it as `shop.store`. When shops gain several stores, keeping `shop.store` as "the first one" lets old code compile and run, and it silently picks whichever store has the lowest id: a charge priced with that store's settings, an email branded with its logo, a fallback `order.store || shop.store` that sends the wrong store's message. None of it fails; it is just wrong for every shop with a second store.

- **How to check.** Find every accessor that returns one record from the many (an ordered single-record association, `.first`, a `default_` method) and grep its readers. Each reader already has, or can get, the specific record it means: the order's store, the store in the URL, the store on the customer's account. Point it there, then delete the accessor and its fallbacks. Keep one only when a product rule says which record it is ("the store the shop marked primary"), and name that rule in the code.

- **Checklist wording (moved from SKILL.md):** Nothing picks "the" one after one becomes many: when the diff, or the feature it continues, turns a one-to-one into a one-to-many, every accessor that returns a single record from the many (`first`, lowest id, `default_*`, a single-record association with an order) and every fallback to it (`order.store || shop.store`) is listed with its readers. Each FAILS unless a product rule says how that record is chosen, and the finding names the specific record each reader should use instead. (N/A: no cardinality change in scope)

### §B14. A guard against a delete counts only what the delete would harm

- A shop could not delete a storefront "that has checkouts". Every checkout counted, so one guest who opened a checkout and left (expired) locked the storefront forever, and a test environment, where nobody completes payments, filled with storefronts nobody could delete. The guard existed to keep payment history; only paid checkouts, and ones still in progress, hold any.

- **How to check.** List every status or state the related record can have and decide, for each, whether deleting the parent harms it. Count only those. Expired, failed, cancelled, archived and soft-deleted rows go with the parent or are cleaned up first. Then read the message as the person who hit it would: it names what blocks the delete in their words and says what to do instead ("turn it off").

- **Checklist wording (moved from SKILL.md):** A guard that refuses a delete or removal counts only the related records the delete would harm, and the evidence lists each status or state the related record can have with a verdict (blocks, goes with it). A guard that counts every related row, so an abandoned, expired, failed or archived one blocks the delete, FAILS, as does a message that names an internal term or no way forward. (N/A: no delete guard in scope)

### §B15. A change moves only the states it is for

- A change is written with one state in mind, and the line it touches is reached by others. Each of these fixed the state in view and broke one nobody listed:

- An order page showed its payment method as `order.paymentMethodName || 'Store credit'`, so a failed card payment, with no method name, read "Store credit". A reviewer suggested falling back to "Store credit" only when the saved method is store credit. Before anything is saved, the customer's choice lives in the unsaved form, so a customer who had just picked store credit now saw "-".
- `count || 0` became `count ?? 0` to keep a real `0`, and `NaN` from a failed parse now reached the screen.
- An early return for a missing quantity, `if (!quantity) return`, also skipped a quantity of `0`.
- A stricter validation (a maximum length, a required field) rejected records already saved under the old rule, so every later edit of them failed.
- An order email swapped its footer whenever its sender changed, as a reviewer had suggested. A saved draft opened before the storefront list loaded was signed as the shop on the first pass, then "changed" to its storefront when the list arrived, so the storefront's footer showed twice. The suggestion was walked only against a person picking another storefront.
- A reviewer suggested reading a shop's storefronts straight from the shop instead of through the old lookup, which also checked the shop's plan, so shops on a plan without storefronts listed them again.
- A badge showed "in progress" when an order was `PAID` or `PACKED` and missed `QUEUED`, the third state that is also pending: a condition that tests some values of a status enum but not all of them leaves the rest behind. List every value of the enum with the result.
- A delivery estimate fell back to the order's created time when no ship date was set, so it showed a time the order would never ship: a fallback must not substitute a value with a different meaning. No value means show nothing.
- A product page without access to a supplier's record dropped the supplier's name from the page: on missing access, hide the link, not the content the link pointed from.

- **How to check.** For each changed condition, fallback, default or validation, write down every state that reaches it: read each input where it comes from (the saved record, the unsaved form, the URL, a default), and list its values, including empty, each option of a choice, and records saved before the change. Then list when each input arrives (still loading, loaded, loaded after a first pass that ran without it, retried) and each path that reaches the line (every caller, with the checks each runs before it). Next to each row, write what happens before and after. Only the rows the change is for may move. Run the code when the result is not plain from reading it.

- **A suggestion is a change too.** A fix proposed in a review is code someone will write because the reviewer asked, so it gets this walk before the comment is drafted, not after the author ships it. A suggestion whose table moves a row it is not for is rewritten until it doesn't, or dropped. Reading is not enough for one that changes behaviour, since the row the reviewer didn't think of is the one it breaks: apply it to a scratch copy of the branch, write the test for the break it fixes, run the suite and each row of the table, and only then ask for it, with `ran:` and the result in the evidence. When it can't be run, ask for the outcome and the test that proves it, not the code, and say it wasn't run. When the code handles content people write, the rows include every shape on §B2's list: a fix walked only against the case in the comment fixes that case and breaks the next shape, as a "read a line break as a space" suggestion did when bold text set against a comma was the next footer tried.

- **Checklist wording (moved from SKILL.md):** A change moves only the states it is for: for each changed condition, fallback, default or validation, and for each one a finding proposes, the evidence lists every state that reaches the line (each value its inputs can hold: saved and unsaved, empty, each option of a choice, each existing record; when each input arrives: before and after data loads, a first pass and a later one, a retry; and each path that reaches the line, with the checks it runs first) with the result before and after. A state outside the change's purpose whose result moves FAILS; a proposed fix that moves one is rewritten or dropped before it is reported. A proposed fix that changes behaviour is run, not only read: applied to a scratch copy with a test for the break it fixes, then the suite and each listed state run, and the evidence says `ran:` with the result; one that can't be run is asked for as the outcome and its test, not as code. (N/A: no condition, fallback, default or validation changed or proposed)
### §B16. A stored value is read in every state it can reach

- A value written now and read later meets everything that happens in between. By the time it is read it can be missing, stale, written by an older version of the code, someone else's, half-written, or written by two writers at once, where the copy that wins is decided by a stamp taken before the slower one read its source; and code written along the path the feature was built on handles one of those.

- An order page reads `?receipt=<id>` from its address to thank the buyer. Opened from the browser's history a week later, the address names an order since refunded. Opened from a link someone shared, it names another shop's order. Opened after the session expired, the page can't load the order at all. The page reaches each of these with no new code, and each needs its own answer.

- A value also waits under the rules it was written by. A product note whose editor allows only bold is shown on the storefront through a shared viewer that defaults to links and images too; the editor's limit never reaches the reader, so a note saved by another route (an import, an older version, an API call) shows a link or image the editor would have refused. A coupon code validated on write (upper case, fixed length) and parsed loosely on read (trimmed, case-folded, prefix-matched) accepts what no one could enter. Each reader of a value reads it under the rules it was written by, and a shared component with a wider default gets the narrow schema passed at every reader.

- The same habit catches a sign-in hint cookie that outlives its session, a draft saved by an older version in a shape the new code can't read, a retried job whose first run half-finished, and a script that updates its own install and then reads a path it stored before the update.

- **A write still in flight** is a stored value that is not stored yet, and the screen keeps living while it runs. Further edits made during it land on a value the save will overwrite or miss; the view closing or unmounting before it finishes drops the result, the error or the confirmation; a second click, tap or key press starts a second write. Examples: an editor that autosaves while the user keeps typing, then marks the older text as saved; a file upload whose dialog is closed halfway, leaving a half-attached record; a checkout button pressed twice on a slow network. Each needs its answer (disable, queue, cancel, or finish in the background and say so).

- **How to check.** For each value the diff writes for later or reads from earlier, write the table: the value, each state it can be in when read, each event between the write and the read, and the `file:line` that handles each, or "unhandled". A row with no handler is the finding. A form value the user submits is §B5's; this box is for values that wait.

- **Checklist wording (moved from SKILL.md):** A stored value is read in every state it can reach: for each value the diff writes for a later step or reads from an earlier one (a cookie, a cache or storage entry, a URL or query parameter, a file, a row, a flag), the evidence is a table with one row per state or event and the `file:line` that handles it, or "unhandled". The states are what it can be when read (missing, stale, written by an older version, another user's or session's, half-written, written by two writers at once, with which copy wins and by what stamp, written under narrower rules than the reader applies: a closed formatting schema, a validation or an allowlist the reader, or a shared component defaulting to a wider schema, does not pass on); the events are what can happen between the write and the read (reload, sign-out or expiry, back and forward, retry, restart, a second tab, an update or deploy). A write still in flight gets rows too: a further edit during it, the view closing or unmounting before it finishes, a second click. A row with no handler FAILS. A submitted form value is §B5. (N/A: the diff writes or reads no value that waits for a later step)

### §B17. A sibling or parallel path shares the original's rules and guards

- A new field, path or kind of record is usually built by copying the shape of one that exists, and the copy carries the code but not the rules that grew around the original: the fallback when it is blank, the validation, who may use it, what it shows when empty, its default, and the guards that keep it safe (waiting while a connection is in an errored or disconnected state, skipping a deactivated owner, a limit, a retry). Before accepting the new one, list every rule its sibling has, one row each, and give each a verdict for the new one: same, differs on purpose, or missing. A difference is not settled by writing it into help text or a comment; it goes to whoever owns the behaviour as a decision, with the sibling's behaviour beside it.

- Examples: a new sender-name setting with no fallback when blank, while the signature setting beside it falls back to the shop's name; a scheduled send from a new kind of account that skips the wait-while-errored guard the original kind has; a new payment method that skips the fraud check the cards have; a new import path that skips the validation the upload path runs.

- **Checklist wording (moved from SKILL.md):** A sibling or parallel path shares the original's rules and guards: when a new field, path or kind of record does what an existing one already does, the evidence lists every rule the sibling has (a fallback on blank, a validation, a permission, an empty state, a default, and each guard: an errored or disconnected state, a deactivated owner, a limit, a retry) with a verdict for the new one: same, differs on purpose, or missing. A rule the sibling has and the new one lacks, with no recorded decision, FAILS, and so does a difference whose only trace is help text: it goes to the owner as a decision, with the sibling's behaviour beside it. (N/A: the diff adds no field, path or kind of record that does what an existing one does)

- **Shared lists live in one place.** A list two units both need (the statuses a guard accepts and the fetcher reads, the repos a setup script prepares and an install script updates, the ticket prefixes a hook accepts and a commit check accepts) is written once, in a shared file both read. Two copies agree on the day they are written and drift after: one tool accepts a value the other rejects, and the person is blocked by the one that was not updated. When a diff adds a value to one copy, grep the other places that name the same values; a copy left behind is a finding, and so is a second list that should have been one. Example: a ticket-prefix list in a hook for a new tracker, while the commit check still knows only the old prefix.

### §B18. A reliance on another unit's internal behaviour is a hidden contract

- Some code works only because another unit does something it never promised in a signature: the base class calls the hook, the framework yields to the block, the parent's method runs because the override calls `super`, a model fires its callback, the host calls the plugin. Nothing in the code at hand says so, so a change on the other side (an override that stops calling `super`, a refactor that no longer fires the callback) removes the behaviour and everything still compiles and reads well. For each reliance the diff adds or touches, name it, then prefer a seam the owner can see (the check passed as an explicit argument, an interface the owner declares), and pin what stays implicit with a test that fails when the other side stops. After integrating upstream work (a merge, a rebase, a dependency bump), trace each reliance again: the diff of the integration will not show a thing that stopped being called.

- Examples: a validation passed as a block the base class yields to, lost when a subclass's override was rewritten without calling `super`, with no test failing; a model callback that no longer fires after the code that triggered it was refactored; a plugin hook skipped once the host stopped calling it.

- **Checklist wording (moved from SKILL.md):** A reliance on another unit's internal behaviour is a hidden contract: for each place the diff's code works only because another unit calls `super`, yields to a block or passes a function, fires a callback or an event, or calls a template method (or the diff changes a unit that others rely on in this way: an override, a refactor of a base class, a handler's signature), the evidence names the reliance and the seam that makes it visible to the owner (an explicit argument, return value or interface) or the test that pins it. A reliance with neither FAILS, and when the diff merges, rebases or bumps upstream work, each reliance in the touched units was traced again to confirm the other side still does it. (N/A: nothing in the diff depends on, or changes, behaviour another unit is expected to perform)

### §B19. A value an action uses comes from the record being acted on

- A screen shows a selection: the current workspace, the chosen account, the open tab, the route's id. Code written there reads the selection because it is at hand. But the action is on a record, and the record knows what it belongs to; the selection says only what the viewer last looked at, and it can differ from the record. The same action is also reachable from other screens (a deep link, a notification, a search result, a bulk list) where the selection is another one or none.

- Examples: a "duplicate" button that stamps the copy with the workspace selected in the header, not the original's workspace, so a copy made from a search result lands in the wrong place; an invoice "send" that takes the sender address from the signed-in profile's default account instead of the account the invoice was raised under; a map pin saved with the tab filter's region instead of the pin's own.

- **How to check.** For each value an action reads, say where it comes from: the record, or ambient context (a store, a route parameter, a selected id, "current anything"). Ambient is a finding unless the value is about the viewer rather than the record. Then list every entry point the screen can be reached from and the context each leaves, and say what the action uses in each.

- **Checklist wording (moved from SKILL.md):** A value an action uses comes from the record being acted on, not from ambient context: for each value a new or changed action reads (an owner, an account, a region, a workspace, a currency), the evidence says whether it comes from the record or from a selection or "current" store, and a selection that merely mirrors the record FAILS unless it is the viewer's own. The evidence also lists each entry point the screen opens from (a list, a deep link, a notification, a search result, a bulk action) with the context each leaves and what the action uses there. (N/A: the diff reads no value from context in an action)

### §B20. Records that move leave nothing pointing at the old owner

- Moving a record to a new owner, parent, group or account, or reassigning it, changes the rows that describe it too. Other tables point at it by id or by the old owner: a log of changes, activity feed entries, attachments, notes, child items, scheduled jobs. Code that updates the one column on the record leaves those pointing at the old owner, so the new owner cannot see the history, the old owner still sees it, or a later delete of the old owner removes rows that belong to the moved record.

- Examples: a project moved to another team whose comments and files stay in the old team's space; a customer's tickets reassigned to a new agent whose audit log still names the previous agent as the owner; a document handed to another folder while its share links, versions and view counts stay behind.

- **How to check.** List everything that references the record (foreign keys, polymorphic references, join tables, jobs, search indexes, caches) and give each a verdict: moved with it, kept on purpose (history stays with the old owner, and why), or refused.

- **Checklist wording (moved from SKILL.md):** When records move or are reassigned to a new owner, parent or account, every other row that points at them (logs, activities, attachments, notes, child items, jobs, indexes) is listed from the schema and given a verdict: moved with the record, kept on purpose with the reason, or refused. A reference nobody listed FAILS. (N/A: the diff moves or reassigns no record)

### §B22. Turning work off also turns off its in-progress state

- Switching work off (a query given `enabled: false`, a poller paused, a job skipped, a fetch blocked by a flag) leaves its status field at "pending", "running" or "loading", because nothing ever started to move it on. A reader that shows a spinner for that status shows it for ever. Grade the status the off switch leaves, not only the work.
- Check each way the work can be off: closed, empty, no results, flag off, not yet asked. For each, what do the status and the screen say? The answer is "nothing is running", never "loading".
- Examples: a disabled poller whose spinner keeps turning; a skipped background job whose row still says "running"; a fetch blocked by a flag while the page waits on it for ever; a query disabled for a closed day whose pending state shows a skeleton.

### §B21. A check that a write depends on runs under the write's lock

- Two kinds of read go stale before the write that relies on them. A check-then-act on shared state (is there a row yet, is the balance enough, is this the first one) lets two requests both pass the check before either writes. A state read before a slow call (an LLM request, an outgoing HTTP call, a queued job's wait) can change while the call runs: another request answers the message, the record is archived, the person edits it. In both, re-read the state under the lock or transaction that writes, and act only if it still holds; when no lock can be taken, the race is an open finding with what each interleaving does.

- Examples: a reply generator that read "no reply yet" before a minute-long model call and saves its draft after a person already replied; a coupon created only if its code does not exist, checked outside any lock; a validator that checks a limit before the command takes its lock; a webhook handler that reads an order's status, calls the payment provider, then writes a status the order no longer has.

```ruby
@first = !shop.storefronts.exists?        # FAIL: checked before the lock, so two creates both see none
shop.with_lock { record.save! }

shop.with_lock do                         # PASS: lock, then check, then write
  @first = !shop.storefronts.exists?
  record.save!
end
```

- **Slow call.** Read what the call needs, make the call outside any lock, then take the lock, re-read the state the decision rests on, and write only when it still holds:

```ruby
draft = model.reply_to(message.body)        # slow, no lock held
message.with_lock do
  next if message.replied?                  # re-checked under the write's lock
  message.update!(draft_reply: draft)
end
```

- **Rails how-to.** `record.lock!` or `record.with_lock { }` takes a row lock inside a transaction; `Model.lock.find(id)` reads and locks at once; `create_or_find_by` with a unique index, or `first_or_create` / `find_or_create_by` backed by a unique index and a rescue of the unique violation, closes a create race. A contract or validator runs before any lock, so a check that must see committed state belongs after the lock in the write (rails §RL3b). Other stacks: `SELECT ... FOR UPDATE`, a conditional `UPDATE ... WHERE status = 'pending'` whose row count says who won, an optimistic version column.

- **How to check.** Enumerate the added lines for `exists?`, `lock`, `with_lock`, `first_or_create`, `find_or_create`, `count`, and every call to a model, HTTP client or queue; for each check or read a write depends on, name the lock or transaction it runs under, or state the race.

- **Checklist wording (moved from SKILL.md):** Every check-then-act on shared state, and every state read before a slow call (an LLM request, an HTTP call, a queue), is re-checked under the lock or transaction that writes; one that is not is an open finding naming the interleaving. (N/A: no check-then-act and no state read before a slow call)

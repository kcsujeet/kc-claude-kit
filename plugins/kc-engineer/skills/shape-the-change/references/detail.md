# kc-engineer:shape-the-change detail

### Full wording before the steps rewrite

- The whole `SKILL.md` body as it was, moved verbatim (headings two levels down). Read the part a step or box points to.

### Shape the change

- Code can be right line by line and be the wrong shape; review rounds then fix lines and the shape stays. Write the design and compare it with another one before any code, so the person approves a shape and not a diff.

#### Procedure

1. **Write the shape file** at `$(git rev-parse --git-path kc-shape)/<branch>.md` in the checkout the work happens in (nothing is committed). Copy the template below and fill each box.
2. **Sixteen dimensions, one line each:** need, existing, ownership, simplicity, scale, correctness, data, compatibility, performance, security, failure, testability, user, convention, cost to keep, scope. Each line ends `| evidence: <evidence>`: `search: <command> => <n> hits`, a `path:line` that exists, a number with what it counts, or `n/a: <reason of 3 or more words>`. A bare n/a fails. `check-shape.sh --dimensions` prints the names.
3. **Wheel, then existing.** Before any shape, one `- wheel: <what the whole change does, in plain words> | searched: <what> => <n> hits | verdict: <what each hit is>` line: does a route, a library function or a component of the UI library already do the whole job? Examples: an id filter on a list when a show endpoint already returns one record; a date helper beside a date library the project installs; a modal built when the UI library has one. kc-reviewer's `wheel-leads.sh` lists starting points when it is installed; it never limits the search. `check-shape.sh` refuses a missing line, a job with code identifiers, and a search with no count. A trivial declaration needs no wheel line.
- **Existing first.** The §SH2 search is run again from the repo root (`--root` to change it) with read-only programs only (rg, grep, ls, wc, find, git ls-files, git grep, git log); a different hit count fails. A near-duplicate of a step, a single-purpose prop where a slot fits, a hand-rolled queue where the library has one: each shows up as a search with hits the line does not mention.
4. **Facts first.** A fact the product needs (a mode, a setting, a preference) is stored once, as itself, where it is decided. Deriving it at read time from other fields is a second shape to compare, not the default: every reader then repeats the rule. Examples: an order's fulfilment mode inferred from a boolean plus an options blob, instead of its own field; a storefront's tax setting inferred from which rates exist; a notification preference inferred from three unsubscribe flags; a screen's mode inferred from the URL and a cached value.
5. **Owners.** Name the unit that owns each job (store it, validate it, show it). Two units that both decide the same thing is a finding to fix now.
6. **Compare at least two shapes** (§SH4) on fewer mechanisms, fewer places that know the same fact, less code. Pick one and say why. A shape the person would not choose is not a comparison.
7. **Compatibility (§SH8):** what moves (migration, backfill) and how live callers keep working while it does (old and new side by side, removal last). One flag line per change: yes or no, the reason, who decided. A flag is a product rollout decision (who sees it, when, with what announcement) and the person's to make. A flag is never cover for a data or deploy gap (rows not yet backfilled, code that must ship before the migration): fix those with compatibility and order. Examples: a flag so a new notification default reaches customers gradually (product reason); a flag that hides a new column's readers until a backfill finishes (gap, so no flag: make the readers tolerate empty rows).
8. **Failure (§SH11):** each way it breaks and the signal that would show it (an error, a count, a log line).
9. **Plan and approval (§SH17).** Decide the steps from the size of the change and write them in `## Plan` (`- step review: 0|1 | reason: ...`, `qa`, `video` as `do|skip`, and one `- path: <prefix>` per folder the work stays inside). Show the person the shape and the steps in one message and quote their approval words: the whole of a message they typed. Another branch of the same task needs no new approval: its own complete plan quotes the same words and adds `- follows: <absolute path of the first plan's shape file>`. Then run `bash "${CLAUDE_PLUGIN_ROOT}/skills/shape-the-change/scripts/check-shape.sh" <file>` and build.
10. **Reopen it when fixes stack.** A second review finding or fix for the same unit for the same reason means the shape is wrong. Record each finding with `note-finding.sh "<unit>" "<reason>"` (it appends to `<branch>.findings` beside the shape file); run `check-shape.sh <shape file> --findings <branch>.findings`, which fails a unit with two findings until the shape has `- reopened: <finding> | <what the shape now says> | approval: "<the person's words>"`, and fails a trivial declaration. Then compare again, get approval, change code.

#### A design for what a person sees

- When §SH13 is not n/a, the shape carries `- design: <link or file> (<what was opened and what it sets>)`, or `- design: none found` plus where it was looked for (the ticket, its description, its project; the person is never asked). A design sets structure and behaviour (sections, fields, controls, order, grouping, copy); the app's own type sizes, spacing and colour tokens come from two or three sibling screens, never raw values copied from the design. `check-shape.sh` fails the shape without the line. A spec link in the ticket, plan or project is opened before the shape is written: a design named there and not opened costs a build in the wrong shape.

#### A trivial change

- A change with no new storage, no new unit and no behaviour move (a typo, a copy change, a bug fix inside one unit) needs no shape. Declare it as the shape file's first line, then answer Existing and Scope on the next two lines; the guard and the check accept the file and a reviewer reads the line:

```
trivial: no new storage, no new unit, no behaviour move: fixes the rounding of one displayed total
existing: search: grep -rn "roundTotal" src => 1 hits
scope: 1 file, the total formatter
```

#### Guard

- `guard-shape.sh` denies an edit or write (Edit, Write, MultiEdit, a shell redirect, `sed -i`, `tee`, `cp`, `mv`, a REPL `write(` or `edit(` call) to any file inside the checkout of a branch other than the default one, tests included, until the shape file's approval line (`- [x] §SH17 approval: "<words>"`) quotes the whole of a message the person typed in this session and the plan (`## Plan`: steps and paths) is complete. kc-process's `process-plan.sh approved` judges it. Growth past the `- path:` lines voids the approval. A look-back branch is held by the look-back's own approval line. Shell and REPL detection is best effort: it reads the command text, not what a script it starts will write.

#### The shape file

```markdown
# Fulfilment mode on orders

- design: https://mock.example/fulfilment (opened: the pickup choice sits under the address on the checkout form)
- [x] §SH1 need: staff choose pickup or delivery per order, and reports and emails must follow it. | evidence: 3 readers must follow the choice: reports, emails, API
- [x] §SH2 existing: nothing stores a fulfilment mode yet; the delivery boolean is the nearest thing. | evidence: search: grep -rn "fulfilment_mode" app => 0 hits
- [x] §SH3 ownership: the order model owns the mode and its values; the checkout form sets it; readers only read it. | evidence: 1 owner, the order model
- [x] §SH4 simplicity: | evidence: 2 shapes compared, shape B has 1 place that knows the rule
  - shape A: derive the mode at read time from the old is-delivery boolean plus the options blob.
  - shape B: add a mode column defaulting to the old behaviour and have every reader ask it.
  - pick: B, because every reader asks one field, while A copies the same rule into reports, emails and the API.
- [x] §SH5 scale: a shop has about 10000 orders and every read touches one order. | evidence: 10000 orders per shop
- [x] §SH6 correctness: an empty or unknown mode reads as the boolean's value, never an error. | evidence: 2 edge cases: empty mode, unknown mode
- [x] §SH7 data: the mode is decided at checkout and stored once on the order as its own field; the address is read only for delivery. | evidence: 1 column on orders
- [x] §SH8 compatibility: existing orders get the mode in a backfill; readers tolerate an empty mode meanwhile; the boolean goes in the last phase. | evidence: 1 backfill
  - flag: the mode field, its readers and the backfill | no | reason: readers tolerate empty rows, so there is no data gap to hide | decided-by: shop owner
  - flag: the new pickup option shown at checkout | yes | reason: customers get it gradually, starting with one pilot storefront | decided-by: shop owner
- [x] §SH9 performance: one column on a row that is already loaded; no new query. | evidence: n/a: no new query or loop
- [x] §SH10 security: no new endpoint, permission or input; staff already edit orders. | evidence: n/a: no new endpoint or permission
- [x] §SH11 failure: an order saved with no mode, or a reader still using the boolean. | evidence: 2 failure modes, each with a signal below
  - failure: an order saved with no mode after the backfill | noticed-by: a count of orders with an empty mode, alerted daily
  - failure: a reader still using the boolean | noticed-by: the report totals differ from the order list in the tests
- [x] §SH12 testability: a reader spec per mode and one for an empty mode. | evidence: 3 specs
- [x] §SH13 user: staff see the mode on the order list and pick it at checkout. | evidence: 2 screens change
- [x] §SH14 convention: a new order field follows how the other order fields are stored and read. | evidence: 2 sibling fields use the same pattern
- [x] §SH15 cost to keep: one column and one backfill to delete after the last phase. | evidence: 2 things to remove later
- [x] §SH16 scope: the model, the checkout form, reports and emails; nothing else. | evidence: 4 areas touched
- [x] §SH17 approval: "shape B, ship it behind the pilot flag" (shop owner, in chat)

## Plan

- step review: 1 | reason: one round is enough for a change this size, with one place that knows the rule
- step qa: do | reason: staff see the mode on the order list and at checkout
- step video: skip | reason: no screen is new, the mode is one more control on the checkout form
- path: app/orders/
- path: spec/orders/
```

#### Checklist

- The shape file's boxes, in order; `check-shape.sh` grades them before approval and `guard-shape.sh` holds source edits until the file is approved and the plan is approved. (N/A for all: the change adds no source code)

- [ ] §SH1 Need: what the change must do, in the person's terms.
- [ ] §SH2 Existing: the search for what the codebase already has, re-run by the check; same hit count.
- [ ] §SH3 Ownership: which unit owns which job; no two units decide the same thing.
- [ ] §SH4 Simplicity: at least two shapes compared on fewer mechanisms and less code, with the pick and why.
- [ ] §SH5 Scale: how big the data and traffic get, and what grows with it.
- [ ] §SH6 Correctness: the edge cases (empty, null, zero, unknown) and how each reads.
- [ ] §SH7 Data: where each fact lives, stored as itself or derived, and why.
- [ ] §SH8 Compatibility: how existing data and live callers keep working; a flag line per change (yes or no, reason, who decided).
- [ ] §SH9 Performance: queries, loops and payload this adds.
- [ ] §SH10 Security: who may call it, what input it trusts.
- [ ] §SH11 Failure: each way it breaks and the signal that shows it.
- [ ] §SH12 Testability: which tests hold it, at which unit.
- [ ] §SH13 User: what the person using it sees and does differently.
- [ ] §SH14 Convention: which existing pattern it follows.
- [ ] §SH15 Cost to keep: what it adds to maintain and what it lets go.
- [ ] §SH16 Scope: what the change touches, and nothing beside it.
- [ ] §SH17 Approval: the person's words, quoted.

#### Approach checklist

- Asked before writing or reviewing any code, with or without a shape file; not boxes of the shape file. (N/A: the change adds no source code)

- [ ] §SH18 Asked whether this is the best and simplest way, assuming a simpler one exists: one mechanism instead of two, an existing tool, doing less.
- [ ] §SH19 Sketched one other shape and compared it before going line by line: better in a way the person would care about, tell them with its cost; still delivers the ask, take it and say so; changes the ask, the choice is theirs.
- [ ] §SH20 The first idea, yours included, was doubted: code can be right line by line and the wrong shape. In a review, a materially simpler design is the first finding and the line findings it deletes go under it.
- [ ] §SH21 Used the access already had: before starting work somewhere new (a folder, permission, sign-in, second tool), checked whether what is permitted does it, reaching files by path.

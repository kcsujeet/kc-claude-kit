---
name: shape-the-change
description: Use before code that stores something new, adds a unit or mode, or moves behaviour or data: write the shape, compare two, get approval.
---

# Shape the change

Code can be right line by line and the wrong shape. Write the design and compare it with another before any code, so the person approves a shape and not a diff. Examples and full wording: `references/detail.md`.

## Steps

1. Write the shape file at `$(git rev-parse --git-path kc-shape)/<branch>.md` in the checkout the work happens in (nothing is committed). Copy the template below and fill each box.
2. Each of the 16 dimensions (§SH1 to §SH16) is one line: the answer, then `| evidence: ` and a search with its hit count, a `path:line`, a number, or `n/a: <reason of 3 or more words>`. A bare n/a fails.
3. Wheel and existing first: before any shape, ask what already does the whole job (a route that returns it, a library function, a component of the UI library), starting from `wheel-leads.sh` in kc-reviewer when installed, and write the one `- wheel:` line. Then search for what the codebase already does for this job. `check-shape.sh` runs the §SH2 search again from the repo root and fails when the hit count differs; a cited `path:line` must exist.
4. Facts and owners: a fact the product needs is stored once, as itself, where it is decided; deriving it at read time is a second shape to compare. Name the unit that owns each job; two units deciding the same thing is a finding to fix now.
5. Compare at least two shapes (§SH4) on fewer mechanisms, fewer places that know the same fact, less code. Pick one and say why.
6. Compatibility (§SH8): what moves (migration, backfill) and how live callers keep working meanwhile. One flag line per change: yes or no, the reason, who decided. A flag is a product rollout decision; never cover for a data or deploy gap.
7. Failure (§SH11): each way it breaks and the signal that shows it (an error, a count, a log line).
8. Decide the steps yourself from the size of the change and write them in the shape file's `## Plan`: `- step review: 0|1|2 | reason: ...` (self-correct rounds), `- step walk: do|skip`, `- step video: do|skip`, `- step rework: do|skip`, each with a one-line reason, and one `- path: <prefix>` per folder the work stays inside (tests included). Show the person the shape and the steps in one message, and quote their approval words (§SH17): the whole of a message they typed. The plan holds for the branch's whole life, review and QA fixes included; a change that touches a file outside the paths voids the approval, so propose the new shape ("The plan has grown...") and wait for a new typed approval. A review round past the plan's count is refused unless the person types "approve extra round". Run `bash "${CLAUDE_PLUGIN_ROOT}/skills/shape-the-change/scripts/check-shape.sh" <file>`, then build.
9. Reopen it when fixes stack: record each review finding with `bash "${CLAUDE_PLUGIN_ROOT}/skills/shape-the-change/scripts/note-finding.sh" "<unit>" "<reason>"`. A unit with a second finding needs a `- reopened: <finding> | <what the shape now says> | approval: "<the person's words>"` line, and `check-shape.sh` fails without it.
10. A change a person sees (§SH13 is not n/a) needs a `design:` line: look for the design yourself (the ticket, its description, its project), open every design it links, then write its link and what it sets (sections, fields, order, behaviour; the app's own type, spacing and colour tokens still come from sibling screens). No design found is `design: none found` plus where you looked, and you carry on: the person is never asked for one. `check-shape.sh` fails the shape without the line.
11. A change with no new storage, no new unit and no behaviour move (a typo, a copy change, a fix inside one unit) gets a short shape: declare it as the file's first lines, still answer Existing and Scope, and still add the plan steps and the person's typed approval (the `trivial:` line never stands in for it):

```
trivial: no new storage, no new unit, no behaviour move: fixes the rounding of one displayed total
existing: search: grep -rn "roundTotal" src => 1 hits
scope: 1 file, the total formatter
```

- `guard-shape.sh` denies an edit or write (Edit, Write, MultiEdit, a shell redirect, `sed -i`, `tee`, `cp`, `mv`, a REPL `write(` or `edit(` call) to any file inside the checkout of a branch other than the default one, tests included, until the shape file's approval line quotes the whole of a message the person typed in this session and the plan is complete (`process-plan.sh approved`). The agent's own words, a message another session relayed and a `trivial:` line never count. A look-back branch needs the look-back's approval instead, never this one. The default branch, a detached head, files outside the checkout and git-dir files (this shape file, the ledger folder) are never blocked.

## The shape file

```markdown
# Fulfilment mode on orders

- design: https://mock.example/fulfilment (opened: the pickup choice sits under the address on the checkout form)
- wheel: lets staff choose pickup or delivery for each order and shows the choice everywhere | searched: routes, settings and libraries for a fulfilment choice => 2 hits | verdict: a delivery boolean on orders, no choice of mode; nothing does the whole job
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
- step walk: do | reason: staff see the mode on the order list and at checkout
- step video: skip | reason: no screen is new, the mode is one more control on the checkout form
- step rework: skip | reason: a fix here never rewrites an earlier round's fix
- path: app/orders/
- path: spec/orders/
```

## Checklist

- The shape file's boxes, in order; `check-shape.sh` grades them before approval and `guard-shape.sh` holds source edits until the file is approved. (N/A for all: the change adds no source code)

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

## Approach checklist

- Asked before writing or reviewing any code, with or without a shape file. (N/A: the change adds no source code)

- [ ] §SH18 Asked whether this is the best and simplest way, assuming a simpler one exists: one mechanism instead of two, an existing tool, doing less.
- [ ] §SH19 Sketched one other shape and compared it first: better in a way the person would care about, tell them with its cost; changes the ask, the choice is theirs.
- [ ] §SH20 Doubted the first idea, yours included: right line by line can be the wrong shape; in a review a materially simpler design is the first finding.
- [ ] §SH21 Used the access already had: before work somewhere new (a folder, permission, sign-in, second tool), checked whether what is permitted does it, reaching files by path.

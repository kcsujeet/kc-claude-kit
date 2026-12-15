# Save button on the settings panel

- wheel: lets one panel show a different heading style than the others | searched: components and props for a heading override => 1 hits | verdict: the panel takes a title slot already, so no new prop is needed
- [x] §SH1 need: the settings panel shows a save button in its footer. | evidence: 1 button on 1 panel
- [x] §SH2 existing: the shared panel already has a footer slot, so a single-purpose prop is not needed. | evidence: search: grep -n "renderFooter" src/Panel.tsx => 3 hits
- [x] §SH3 ownership: the panel owns the layout; the settings screen owns what goes in its footer. | evidence: src/Panel.tsx:3
- [x] §SH4 simplicity: | evidence: 2 shapes compared, the pick adds 0 new mechanisms
  - shape A: add a showSaveButton prop to the shared panel that only one screen uses.
  - shape B: pass the save button through the existing footer slot from the settings screen.
  - pick: B, because the slot already exists, while the prop teaches the shared panel about one screen.
- [x] §SH5 scale: one panel instance per screen. | evidence: 1 panel per screen
- [x] §SH6 correctness: with no footer given the panel renders none. | evidence: 2 edge cases: empty input, unknown value
- [x] §SH7 data: no stored data; the button reads the form state the screen owns. | evidence: 0 new fields
- [x] §SH8 compatibility: existing callers keep working because the old entry point stays. | evidence: 1 old entry point kept
  - flag: the change and its callers | no | reason: callers keep the old behaviour by default, so no gap | decided-by: shop owner
- [x] §SH9 performance: no new query, loop or payload. | evidence: n/a: no new query or loop
- [x] §SH10 security: no new input from outside the shop. | evidence: n/a: no new input or endpoint
- [x] §SH11 failure: the new path breaks for an unknown value. | evidence: 1 failure mode with a signal below
  - failure: an unknown value reaches the new path | noticed-by: the unit test for unknown values fails
- [x] §SH12 testability: one test per case at the owning unit. | evidence: 3 tests
- [x] §SH13 user: the person using it sees the same screen as before. | evidence: n/a: no visible change planned
- [x] §SH14 convention: it follows the neighbouring unit's shape. | evidence: src/Panel.tsx:1
- [x] §SH15 cost to keep: nothing new to maintain beside the reused unit. | evidence: 0 new files to maintain
- [x] §SH16 scope: only the files named here. | evidence: 1 file, the settings screen
- [x] §SH17 approval: "shape B, reuse what is there" (shop owner, in chat)

## Plan

- step review: 1 | reason: one reused unit, one round is enough
- step walk: skip | reason: no screen changes
- step video: skip | reason: no screen changes
- step rework: skip | reason: small change
- path: src/

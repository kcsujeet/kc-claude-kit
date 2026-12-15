# Fulfilment mode on orders

- wheel: lets staff choose how an order is fulfilled and shows the choice in every report | searched: settings and fields for a fulfilment choice => 1 hits | verdict: only a delivery boolean exists, no field holds the choice
- [x] §SH1 need: staff choose pickup or delivery per order, and reports and emails follow it. | evidence: 2 readers must follow the choice
- [x] §SH2 existing: two readers already derive the mode from a boolean; a third would copy the rule again. | evidence: search: grep -rn "isDelivery" src => 3 hits
- [x] §SH3 ownership: the order type owns the mode; reports and emails only read it. | evidence: src/order.ts:3
- [x] §SH4 simplicity: | evidence: 2 shapes compared, the pick adds 0 new mechanisms
  - shape A: derive the mode at read time from the boolean in every reader.
  - shape B: store the mode on the order as its own field and have readers read it.
  - pick: B, because readers ask one stored field, while derivation repeats the rule in reports, emails and the next reader.
- [x] §SH5 scale: a shop has thousands of orders. | evidence: 5000 orders per shop
- [x] §SH6 correctness: an order with no stored mode reads as the boolean says. | evidence: 2 edge cases: empty input, unknown value
- [x] §SH7 data: the mode is stored once on the order as its own field. | evidence: 1 new field on Order
- [x] §SH8 compatibility: existing callers keep working because the old entry point stays. | evidence: 1 old entry point kept
  - flag: the change and its callers | no | reason: callers keep the old behaviour by default, so no gap | decided-by: shop owner
- [x] §SH9 performance: no new query, loop or payload. | evidence: n/a: no new query or loop
- [x] §SH10 security: no new input from outside the shop. | evidence: n/a: no new input or endpoint
- [x] §SH11 failure: the new path breaks for an unknown value. | evidence: 1 failure mode with a signal below
  - failure: an unknown value reaches the new path | noticed-by: the unit test for unknown values fails
- [x] §SH12 testability: one test per case at the owning unit. | evidence: 3 tests
- [x] §SH13 user: the person using it sees the same screen as before. | evidence: n/a: no visible change planned
- [x] §SH14 convention: it follows the neighbouring unit's shape. | evidence: src/order.ts:2
- [x] §SH15 cost to keep: nothing new to maintain beside the reused unit. | evidence: 0 new files to maintain
- [x] §SH16 scope: only the files named here. | evidence: 3 files: order, report, email
- [x] §SH17 approval: "shape B, reuse what is there" (shop owner, in chat)

## Plan

- step review: 1 | reason: one reused unit, one round is enough
- step walk: skip | reason: no screen changes
- step video: skip | reason: no screen changes
- step rework: skip | reason: small change
- path: src/

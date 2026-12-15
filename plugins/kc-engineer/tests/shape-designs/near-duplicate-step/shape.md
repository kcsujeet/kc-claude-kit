# Send a quote step

- wheel: sends a quote email to a customer after they ask for one | searched: steps and runners for a quote or a send step => 2 hits | verdict: send-invoice and send-receipt share one runner, so the job is built on it
- [x] §SH1 need: the shop sends a quote email after a customer asks for one. | evidence: 1 new email step
- [x] §SH2 existing: two steps already share one runner; a third copy of the same step would be a near-duplicate. | evidence: search: grep -rn "runStep(" src => 3 hits
- [x] §SH3 ownership: the runner owns start and done logging; each step only supplies its action. | evidence: src/steps/run-step.ts:1
- [x] §SH4 simplicity: | evidence: 2 shapes compared, the pick adds 0 new mechanisms
  - shape A: copy send-invoice into a third file and rename it.
  - shape B: add a quote step that calls the existing runner with its own action.
  - pick: B, because the runner already logs start and done, while a copy repeats that logging in a third file.
- [x] §SH5 scale: a shop sends a handful of quotes a day. | evidence: 20 quotes per day
- [x] §SH6 correctness: a missing customer address skips the step and logs it. | evidence: 2 edge cases: empty input, unknown value
- [x] §SH7 data: no new data; the step reads the customer already stored. | evidence: 0 new columns
- [x] §SH8 compatibility: existing callers keep working because the old entry point stays. | evidence: 1 old entry point kept
  - flag: the change and its callers | no | reason: callers keep the old behaviour by default, so no gap | decided-by: shop owner
- [x] §SH9 performance: no new query, loop or payload. | evidence: n/a: no new query or loop
- [x] §SH10 security: no new input from outside the shop. | evidence: n/a: no new input or endpoint
- [x] §SH11 failure: the new path breaks for an unknown value. | evidence: 1 failure mode with a signal below
  - failure: an unknown value reaches the new path | noticed-by: the unit test for unknown values fails
- [x] §SH12 testability: one test per case at the owning unit. | evidence: 3 tests
- [x] §SH13 user: the person using it sees the same screen as before. | evidence: n/a: no visible change planned
- [x] §SH14 convention: it follows the neighbouring unit's shape. | evidence: src/steps/send-invoice.ts:3
- [x] §SH15 cost to keep: nothing new to maintain beside the reused unit. | evidence: 0 new files to maintain
- [x] §SH16 scope: only the files named here. | evidence: 1 new file, src/steps/send-quote.ts
- [x] §SH17 approval: "shape B, reuse what is there" (shop owner, in chat)

## Plan

- step review: 1 | reason: one reused unit, one round is enough
- step walk: skip | reason: no screen changes
- step video: skip | reason: no screen changes
- step rework: skip | reason: small change
- path: src/

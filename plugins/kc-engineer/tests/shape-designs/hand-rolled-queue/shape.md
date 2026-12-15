# Retry failed webhook calls

- wheel: sends emails later in the background and retries the ones that fail | searched: dependencies and jobs for a queue or retry => 1 hits | verdict: the jobs library is installed and already runs and retries background work
- [x] §SH1 need: a failed webhook call is retried a few times before the shop is told. | evidence: 3 retries at most
- [x] §SH2 existing: the queue library already retries and is used for mail; a timer loop would copy it. | evidence: search: grep -rn "enqueue(" src => 2 hits
- [x] §SH3 ownership: the queue owns retry and backoff; the webhook code only enqueues the call. | evidence: src/jobs.ts:3
- [x] §SH4 simplicity: | evidence: 2 shapes compared, the pick adds 0 new mechanisms
  - shape A: write a timer loop that keeps failed calls in an array and retries them.
  - shape B: enqueue the call on the existing queue and let it retry.
  - pick: B, because the queue already retries with limits, while a hand-written loop needs its own backoff and tests.
- [x] §SH5 scale: a shop fires a few hundred webhooks a day. | evidence: 300 calls per day
- [x] §SH6 correctness: a call that fails 3 times is dropped and logged. | evidence: 2 edge cases: empty input, unknown value
- [x] §SH7 data: no new storage; the queue keeps the pending calls. | evidence: 0 new tables
- [x] §SH8 compatibility: existing callers keep working because the old entry point stays. | evidence: 1 old entry point kept
  - flag: the change and its callers | no | reason: callers keep the old behaviour by default, so no gap | decided-by: shop owner
- [x] §SH9 performance: no new query, loop or payload. | evidence: n/a: no new query or loop
- [x] §SH10 security: no new input from outside the shop. | evidence: n/a: no new input or endpoint
- [x] §SH11 failure: the new path breaks for an unknown value. | evidence: 1 failure mode with a signal below
  - failure: an unknown value reaches the new path | noticed-by: the unit test for unknown values fails
- [x] §SH12 testability: one test per case at the owning unit. | evidence: 3 tests
- [x] §SH13 user: the person using it sees the same screen as before. | evidence: n/a: no visible change planned
- [x] §SH14 convention: it follows the neighbouring unit's shape. | evidence: src/mailer.ts:3
- [x] §SH15 cost to keep: nothing new to maintain beside the reused unit. | evidence: 0 new files to maintain
- [x] §SH16 scope: only the files named here. | evidence: 1 file, the webhook sender
- [x] §SH17 approval: "shape B, reuse what is there" (shop owner, in chat)

## Plan

- step review: 1 | reason: one reused unit, one round is enough
- step walk: skip | reason: no screen changes
- step video: skip | reason: no screen changes
- step rework: skip | reason: small change
- path: src/

---
name: debug
description: "Finds out why something is broken, slow, wrong or flaky, by seeing it happen and reading what was recorded, before any fix. Use on \"why does this fail?\", \"why is this slow?\", \"reproduce this\", a bug report or an error link."
---

# Debug a problem

A cause worked out from code alone is a guess. See the problem first.

## Steps

1. Write down each thing that is wrong, who met it and where: a screen, a call, a job, an email, a file.
2. Make it happen again their way: the same entry point, role, version, settings and realistic data. If it does not happen, say so and what you could not match.
3. Read what the failing run recorded (request and status, log line, stack trace, console) before reading code to explain it.
4. Follow the bad value back to where it first goes wrong. When it used to work, find the change that broke it (`git log -S`, blame).
5. State the cause and the evidence. When two causes fit, run the check that tells them apart.
6. Search for the same mistake elsewhere, and list everyone who reads the bad value.
7. Propose the smallest fix that covers them, with a test that fails today.

## A problem in production

- Use the records that exist (traces, job times, slow query log, error tracker) before adding any probe.
- Measure the whole first, then split it into its steps and time each.
- Compare the numbers by size, time, customer and version to see what moves with the problem.
- Check retries, duplicates and half-finished writes near the failure.
- Keep a table of every suspected cause: in, out or open, with the evidence. Build a probe only for an open one.

## What to report

- `Reproduced: <where, with what data, what was seen>`, or `Not reproduced: <why>`.
- The cause, its evidence, and the fix with what it covers.

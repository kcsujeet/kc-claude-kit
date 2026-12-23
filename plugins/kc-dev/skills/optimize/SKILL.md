---
name: optimize
description: "Makes something slow faster by finding where its time goes and fixing that cause: a CI job, a test suite, a page, a query, a build. Use on \"make it faster\", \"why is this slow?\", \"speed this up\", \"it takes too long\"."
---

# Make something faster

The first explanation is rarely the cause. Keep asking why until a measurement answers.

## Steps

1. **Agree on the goal** as a number: which time, for whom, how low. Ask what may not be traded for it, such as cost, checks or accuracy.
2. **Measure where it really runs** (the CI machine, production, a user's phone), not only on your own. Note what came from a cache: a cached run says nothing about speed.
3. **Split the total into parts** that add up to it (set-up, loading, waiting, the work itself, clean-up), and take the biggest. In production, use the records that exist (traces, job times, slow query log) and compare them by size, time, customer and version.
4. **Profile that part** and read down to the call that repeats or waits. "The library is slow" is not a cause; "it reads the same file 900 times" is.
5. **Fix the cause**, in this order: stop doing it, do it once, do less of it, do it cheaper.
6. **Change one thing and time both versions in turns** (old, new, old, new), at least five times each. Then run `bash "${CLAUDE_PLUGIN_ROOT}/skills/optimize/scripts/compare-timings.sh" <before.txt> <after.txt>`, one time per line. Keep the change only when it says faster.
7. **Prove nothing was lost**: same results, same checks, same accuracy.
8. Go back to step 3 until the goal is met. The biggest part has moved.

## Do not stop early

- More machines, more processes or a more even split hide slow work; they do not fix it. Offer them only once the cause is fixed, or when the person asks.
- Before you call a tool or a library too slow, check your own setup of it. A first trial is often slow for a reason that is yours.
- "It can't go faster" needs the profile that shows it. While one part is much bigger than the rest, there is more to find.
- When the numbers disagree with your explanation, the explanation is wrong.

## Keep a record

- One table with every step tried: what changed, before, after, kept or dropped, and why. Include what failed, so nobody tries it twice.
- Say what each number was measured on, and how many times.

## Examples

- Read `references/typescript-ci.md` before you speed up a TypeScript test suite or its CI jobs.

---
paths:
  - "**/*.test.*"
  - "**/*.spec.*"
  - "**/*_test.*"
  - "**/*_spec.*"
  - "**/test_*.py"
  - "**/__tests__/*"
  - "**/spec/**/*.rb"
  - "**/test/**/*.rb"
---
# Tests

- Write the test first and see it fail for the right reason. A bug fix has a test that fails without the fix.
- Test a behaviour once, beside the unit that owns it; a caller's test checks only how it calls.
- Assert what a user or caller sees (text, role, returned value, sent request), never a class name or an internal.
- Assert the exact value when it is known, not "truthy", "more than zero", only a status code, or a pattern a longer number also matches.
- Test both sides of a condition that shows, allows or routes something.
- Cover the unhappy cases on purpose: empty, expired, refused, sent twice.
- Mock only what the project does not own: network, clock, browser, vendor code.
- Never wait out real time. Freeze the clock when the behaviour depends on it, use fake timers for a delay, and wait for the page with `findBy` or `waitFor`.
- Build a screen once per starting state and check everything about it in that test. A new test is for a new state or action, not for one more check.
- Enter text in one go (paste it or set the value), unless what happens at each key matters.
- Check that something is gone, or was never called, only after the page has updated: wait first for something the change adds.
- Set every attribute the code branches on; build old or foreign data in its real shape.
- Do not pick a record with `first` or `[0]` from an order that can tie.
- A test is worth what it catches. When you write, merge or rewrite tests, break the code on purpose and see them fail (`plant-bugs.mjs` in the `test` skill does it for the changed lines).
- Never skip, disable or loosen a test to get to green; say so when a test itself is wrong.

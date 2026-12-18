---
name: reproduce-the-issue
description: Use before fixing a reported problem, or a review finding about behaviour: reproduce it the way the reporter met it (entry point, runtime and version, environment, real-shaped data), read what the failing run records before the code, write a Reproduced: line per problem.
---

# Reproduce the issue

A cause reasoned from code alone is a guess. Before any fix, see the problem happen where its reporter met it. Examples and the full wording: `references/detail.md`.

## Steps

1. List the problems: one entry per thing that is wrong, each with who met it and how (a screen, an API call, a job, an email, an export).
2. For each, rebuild the reporter's conditions: their entry point, runtime and version, environment, and real-shaped data (the long name, the empty list, the old record). A copy of one layer (a template rendered alone, another browser version, a fixture) is not a reproduction.
3. Reproduce it there, on the surface the reporter used: look at the screen, make the call, run the job, open the email or file. An app on a local port served from a checkout with no changes is not held by the QA walk switch: the browser tools open it without asking anyone to allow a walk.
4. Read what the failing run records (the request and its status, the log line, the stack trace, the console) before reading code to explain it.
5. When it does not reproduce, say so and why (a version, a record, a setting you could not match); never write the cause you expect as if it were seen.
6. Put a `Reproduced:` line per problem in the proposal, or `Not reproduced: <why>`. The proposal is approved before any build.

## Checklist

- [ ] §RP1 Reproduced: <the reporter's entry point, environment, data, what was seen>, or Not reproduced: <why>, in every cause-and-fix proposal; a copy of one layer is no reproduction. (N/A: no problem reported)
- [ ] §RP2 What the failing run records (request and status, log line, stack trace) was read before any code was read to explain it. (N/A: no problem reported)
- [ ] §RP3 A problem seen in an app was reproduced on a local port served from a checkout with no changes (the QA guard does not hold it); one that needs a change in place is said to. (N/A: nothing to see in an app)

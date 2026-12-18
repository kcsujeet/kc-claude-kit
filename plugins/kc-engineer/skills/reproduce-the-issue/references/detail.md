# kc-engineer:reproduce-the-issue detail

### Reproduce the failure first, the way the reporter met it

- Their entry point, renderer or runtime and version, environment, real-shaped data. A copy of one layer (a template rendered alone, another browser version, a fixture) is not a reproduction.
- Read what the failing run records (the request that failed and its status, the log line, the stack trace) before reading code to explain it. A cause reasoned from code alone is a guess until the failing run shows it.
- The proposal names that evidence for each problem on a `Reproduced:` line (the screenshot, the failing request, the log line), or says `Not reproduced: <why>`. The box below is required in every cause-and-fix proposal, and the person's approval of the proposal comes before any build.
- A review finding about behaviour is reproduced the same way before it is fixed or dismissed.
- Reproducing is looking, not QA: on a checkout with no changes it needs no QA walk switch.

### Examples

- A shop's public order page that sent signed-out customers to the sign-in screen, traced through the page's code and a backend test, when the browser's network log showed at once that the first request to answer 401 was an admin-only lookup.
- A job that failed overnight, explained from its code when its log named the row it stopped on.
- A checkout total "wrong for some customers", fixed in the price rule, when the order that showed it carried a discount code the test data never had.

### Checklist

- [ ] §RP1 Reproduced: <reporter's entry point, environment, data, what was seen>, or Not reproduced: <why>, in every cause-and-fix proposal; a copy of one layer (a template rendered alone, another browser version, a fixture) does not count. (N/A: the task reports no problem)
- [ ] §RP2 What the failing run records (request and status, log line, stack trace) was read before any code was read to explain it. (N/A: no problem reported)
- [ ] §RP3 A problem seen in the app was reproduced in an app on a local port served from a checkout with no changes, which the QA guard does not hold (no one asked to allow a QA walk); one that needs a change in place is said to. (N/A: nothing to see in an app)

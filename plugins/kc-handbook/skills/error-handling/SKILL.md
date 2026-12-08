---
name: error-handling
description: "Error-handling conventions for source files: no swallowed errors, typed errors with stable codes, one error envelope, actionable messages, field-level validation errors, structured logging. Use when writing or reviewing code that throws, catches, logs, or returns an error or validation failure."
user-invocable: false
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,rb,py,swift,go,java,kt,php,cs,rs}"
---

# Error handling

## Review checklist

- Fail early, fail loudly, never swallow.

- [ ] Tick every box for each construct you add or change. Report each: PASS, FAIL (file:line) or N/A (why).

- [ ] §EH1 No empty catch, and no catch that only logs. Either handle it meaningfully or let it propagate.
- [ ] §EH2 Throw a typed error with a stable machine-readable code. An unexpected error surfaces as a server error and pages someone; it does not get mapped to a friendly success.
- [ ] §EH3 One error envelope for the whole surface, with a code, a human message, and optional details. Do not invent a second shape per endpoint.
- [ ] §EH4 A message says what failed and what to do about it. "Something went wrong" is not an error message.
- [ ] §EH5 Validation failures return the field-level issues, not a single sentence the client cannot act on.
- [ ] §EH6 Every error code maps to real copy and a real recovery action in the UI. No silent failure, no generic alert as the catch-all.
- [ ] §EH7 Log with structured context (the ids that identify the record and the request), never a bare interpolated string.

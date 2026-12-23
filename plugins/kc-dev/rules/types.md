---
paths:
  - "**/*.{ts,tsx,swift,kt,rs,go,cs,java}"
---
# Typed code

- No `any`, no cast or non-null assertion to silence an error, no unexplained suppression comment. Fix the type, or use `unknown` and narrow it.
- Parse input from outside (a request, an API, stored JSON) once at the edge, and take the type from the schema.
- Reuse the existing type instead of writing a second one with the same fields.
- Make a type as narrow as its readers need: drop `| null` or `| undefined` nobody treats differently.
- Prefer named exports. Give a fixed set of values one enum or union, placed where the repo keeps the others.

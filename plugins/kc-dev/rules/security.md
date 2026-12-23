---
paths:
  - "**/{controllers,routes,api,handlers,webhooks,auth,policies,middleware}/**/*.{ts,tsx,js,jsx,mjs,cjs,rb,py,go,java,kt,php,cs,rs}"
  - "**/{middleware,route}.{ts,js,mjs,cjs}"
---
# Code that handles requests

- The server checks every condition an action depends on: signed in, role, owner, plan, record state. Hiding a button is not a check.
- Look a record up from the caller's own scope, each id in a list included, never by id alone.
- Ids that belong together (a payment and its order, a child and its parent) are checked together.
- The server works out amounts, owners, roles and status; it never takes them from the request. Writes accept a named list of fields.
- A webhook, retry or double click must be safe to run twice.
- Keep secrets and personal data out of responses, logs, errors and URLs. A response names its fields.
- Match a redirect target against an allowlist by exact host.
- Outside input never becomes SQL, shell, HTML or a template: use parameters, argument lists and escaping.

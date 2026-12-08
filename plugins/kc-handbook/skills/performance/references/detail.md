# Performance: examples and edge cases per box

### §PF1. Data crossing a boundary is sized for the receiver

- A payload sized by the sender grows with whatever the sender happens to hold: every linked record a form loaded, every field a request carried, every column a record gained since. Queues, caches, logs and networks then move and store all of it, and the cost shows up far from the line that caused it (a job that waits minutes to be picked up, a cache that evicts early, a log bill), and only on the large cases. Ask what the receiver reads, and send that.

```ts
// Flag: the whole form, each linked record with a full copy of its parent, goes in the body
await fetch('/api/orders', { method: 'POST', body: JSON.stringify({ ...form }) })
// Prefer: the fields the endpoint accepts
await fetch('/api/orders', { method: 'POST', body: JSON.stringify(toOrderPayload(form)) })
```

```ruby

**Checklist wording (moved from SKILL.md):** Data crossing a boundary is sized for the receiver: each hit of the `boundary-payloads.sh` sweep, and each job enqueue, cache write, log line, event, outgoing request or response the diff adds, passes ids or the named fields the receiver reads, not a whole record, a spread or deep copy of state, or raw request input; the evidence names what the receiver reads. Examples: a form that spreads its whole state, linked records and all, into a request body; a handler that queues the raw request parameters instead of the validated values; a cache entry holding a full record where the page reads two fields. **Enumerate with the `boundary-payloads.sh` sweep** (see Sweeps). (N/A: the sweep returns 0 hits and the diff adds no enqueue, cache write, log line, event, outgoing request or response, stated as `grepped boundary payloads: 0 hits`)
# Flag: the raw parameters, whatever the client sent, become the job's arguments
ImportOrderJob.perform_later(params.to_unsafe_h)
# Prefer: the validated values, or an id the job loads
ImportOrderJob.perform_later(order_contract.call(order_params).to_h)
```

- The same shape: a cache entry holding `record.__dict__` where the page reads a name and a price; an event carrying a whole model where its consumers read its id and status; a log line that prints the request body. When a hit is fine (the receiver does read every field, and the record is small and bounded), the evidence says which fields it reads and why the size stays bounded.

### §PF2

- **Checklist wording (moved from SKILL.md):** Filter, sort, aggregate and paginate in the data layer: no rows loaded into application code to filter them there; a list endpoint has a default page size and a hard maximum; no `select *`. (N/A: no query or list endpoint)

### §PF3. Work added to a shared path is paid by every caller

- A function, service, endpoint or query that many callers share costs each of them whatever the new code does. A lookup, a preload, an extra check or a new parameter's default branch added in the shared body runs for the callers that never pass the new parameter too: a request that now also reads the user's settings whether or not the caller needs them, a list that joins a table only one screen displays, a startup step that fetches every account's metadata for one account's feature.

- Examples: an email-sending helper that now loads the recipient's preferences row for every message, though only one template reads it; a report query that left-joins attachments for all reports, while one export uses them; a render helper that measures text on every call so one caller can truncate.

- **How to check.** For each parameter, lookup or step added to a shared path, list the callers (a grep) and say what the unchanged ones now pay (queries, bytes, time). Work only some callers need is opt-in: behind the parameter, loaded lazily, or done by the caller that wants it.

- **Count every per-record load.** An N+1 hides in more places than a loop: an association read per record, a computed field, a condition that decides whether a field is rendered, a cache read per row. Count each, association reads and cached reads included: a query cache or a per-request cache still makes a round trip or a lookup per record, and a query counter or N+1 detector that skips cached queries reports zero while the page pays for each. Measure with a counter that sees them, over three or more records.

- Example (Rails): a serializer attribute guarded by `if: proc { |order| order.store.totals_visible? }` loads the store once per order on every render path, the guard included, even when the attribute itself is preloaded; Prosopite or a spec that counts queries over three orders, with the query cache's hits counted, shows it, while a check that ignores cached queries passes. Other stacks: a GraphQL field resolver reading a relation per node; a template helper calling a cached lookup per row.

- **Checklist wording (moved from SKILL.md):** No N+1 (one query per request path, joined or batched, not one per row; every per-record load counted, association reads and cached reads included, measured with a counter that does not skip cached queries), and no cost added to callers that never use it: for each parameter, lookup or step added to a shared service, function or query, the evidence lists its callers and what the unchanged ones now pay, and work only some callers need runs only for those that ask. (N/A: no per-row read and no shared path changed)

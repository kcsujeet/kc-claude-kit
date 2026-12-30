---
paths:
  - "**/*.{rb,rake}"
---
# Rails

- Put each piece of work in the layer that similar code uses; a controller does not build, save or validate when its siblings delegate.
- Check a rule in one place. A second check needs a lock and a comment saying why.
- Every new association says what happens on delete (`dependent:`). A filter used twice is a `scope`.
- No query per record: preload, or load in bulk where every caller passes. Watch `count`, `exists?`, `pluck` and `sum` inside loops.
- The client picks which records and related data it gets; a serializer shows its own model and hides nothing on its own.
- A read endpoint saves, creates and enqueues nothing. Long work goes to a job.
- A job that handles several items says what happens when one can never succeed: the last retry skips and reports it, and the rest are saved.
- A job is safe to run again from any point, also when it fails after its save: releasing a lock or queuing the next job can fail too.
- Decide what an accepted attribute does when it is present, `null`, empty and missing.
- Replacing a set of links checks access to the ones removed as well as added.
- `insert_all` and `upsert_all` name `unique_by` and get rows without duplicates.
- A migration can be undone, runs in small batches on a big table, and changes only what it is for in the schema file.
- Renaming or retiring a stored value needs a backfill and readers that accept both until it is done.
- A spec builds data the way the app writes it, and an N+1 spec uses three records.

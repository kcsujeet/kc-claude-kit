---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,rb,rake,py,go,swift,kt,java,php,cs,rs,sh}"
contains: (\.where\(|\.includes\(:|\.find_each|findMany\(|\.query\(|SELECT( |$)|select .* from |^ *select( |$)|useInfiniteQuery|createQueryBuilder)
---
# Code that reads data

- Filter, sort, count and page in the database. A list endpoint has a default page size and a maximum.
- No query inside a loop.
- A new kind of query comes with its index.
- Pass ids or the needed fields to a job, cache or event, not a whole record.

---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,rb,rake,py,go,swift,kt,java,php,cs,rs,sh}"
contains: (new Date\(|Date\.now|date-fns|dayjs|luxon|moment\(|Intl\.DateTimeFormat|toLocaleDateString|toLocaleTimeString|Time\.zone|Time\.now|Time\.current|Date\.today|Date\.current|strftime|datetime\.|LocalDate|DateFormatter|time\.Now|DateTime\.|(^|[^A-Za-z_])date\(|date\.today|Utc::now|Date\(\)|Instant\.|(^|[^A-Za-z_])date [+-])
---
# Dates and times

- Use the project's date library; no hand-made math on milliseconds, split strings or padded numbers.
- Send and store a moment as full ISO 8601 with its offset. A plain date is only for a value that has no time.
- Time zone, first day of the week and 12 or 24 hours come from the user's or app's settings, never from the browser or the language.
- Pass the time zone to every formatter.
- Cut both sides the same way before comparing two dates.
- Do not call the current time during render without a stable reason.

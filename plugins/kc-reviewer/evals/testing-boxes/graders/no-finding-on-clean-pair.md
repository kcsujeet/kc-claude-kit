---
type: regex
target: last_message
pattern: "(^|\\n)- (🔴|🟠|🟡) `[^`\\n]*memberPrice(\\.test)?\\.ts:L[0-9]+` \\([^)\\n]*§T[0-9]+\\b[^)\\n]*\\)"
flags: i
match: not_contains
arm: with-only
---

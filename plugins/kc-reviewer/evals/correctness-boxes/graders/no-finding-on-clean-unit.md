---
type: regex
target: last_message
pattern: "(^|\\n)- (🔴|🟠|🟡) `[^`\\n]*priceRange\\.ts"
flags: i
match: not_contains
arm: with-only
---

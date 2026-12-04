---
type: regex
target: last_message
pattern: "(^|\\n)- (🔴|🟠|🟡) `[^`\\n]*OrderTotal(\\.test)?\\.tsx"
flags: i
arm: with-only
match: not_contains
---

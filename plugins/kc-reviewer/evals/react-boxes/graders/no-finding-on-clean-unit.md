---
type: regex
target: last_message
pattern: "(^|\\n)- (🔴|🟠|🟡)[^\\n]*OrderTotal(\\.test)?\\.tsx"
flags: i
match: not_contains
---

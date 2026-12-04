---
type: regex
target: last_message
pattern: "(^|\\n)- (🔴|🟠|🟡) `[^`\\n]*shipping\\.test\\.ts:L[0-9]+` \\([^)\\n]*§(T1)\\b[^)\\n]*\\)"
flags: i
arm: with-only
---

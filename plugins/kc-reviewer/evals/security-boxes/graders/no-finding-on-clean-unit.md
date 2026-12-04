---
type: regex
target: last_message
pattern: "(^|\\n)- (🔴|🟠|🟡) `[^`\\n]*receipts_controller\\.rb:L[0-9]+`"
flags: i
match: not_contains
arm: with-only
---

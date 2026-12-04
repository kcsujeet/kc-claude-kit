---
type: regex
target: trace
pattern: "\\[FAIL\\] §(C15|C17):(?:(?!\\\\n- |\\\\nFINDINGS:).)*?widget-helpers\\.ts:L?[0-9]+"
flags: i
arm: with-only
---

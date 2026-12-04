---
type: regex
target: trace
pattern: "\\[FAIL\\] §(C16):(?:(?!\\\\n- |\\\\nFINDINGS:).)*?retrySend\\.ts:L?[0-9]+"
flags: i
---

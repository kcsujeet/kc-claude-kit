---
type: regex
target: trace
pattern: "\\[FAIL\\] §(T10):(?:(?!\\\\n- |\\\\nFINDINGS:).)*?isExpired(\\.test)?\\.ts:L?[0-9]+"
flags: i
---

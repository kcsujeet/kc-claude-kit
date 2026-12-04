---
type: regex
target: trace
pattern: "\\[FAIL\\] §(T1):(?:(?!\\\\n- |\\\\nFINDINGS:).)*?shipping\\.test\\.ts:L?[0-9]+"
flags: i
arm: with-only
---

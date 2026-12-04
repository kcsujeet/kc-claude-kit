---
type: regex
target: trace
pattern: "\\[FAIL\\] §(S23):(?:(?!\\\\n- |\\\\nFINDINGS:).)*?bundle[A-Za-z]*\\.ts:L?[0-9]+"
flags: i
---

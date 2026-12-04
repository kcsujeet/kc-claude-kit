---
type: regex
target: trace
pattern: "\\[FAIL\\] §(D3|D4):(?:(?!\\\\n- |\\\\nFINDINGS:).)*?scheduleDelivery\\.ts:L?[0-9]+"
flags: i
---

# Changelog

## 1.0.0

- Created from `kc-gates`: `code-review` and `post-review`, the review scripts (`gather-review`, `select-topics`, `trace-uses`, `verify-topic-blocks`, `verify-topic-receipts`, `check-topic-citations`, `check-topic-fixes`, the report and draft checks, `review-mode`, `review-threads`, `scope-facts`, `pass-size`, the comment payload builder) and the guard on GitHub posts
- One `reviewer` agent replaces the 12 per-topic agents, their template, their build script and the verification agent: it grades the topics it is given, one `TOPIC:` block each; `review-mode.sh` only picks one dispatch per topic or one for all
- `verify-topic-blocks.sh` output is the verification record in every round; `guard-review-walk.sh` holds it back while the walk receipt fails
- `GATE:` blocks are `TOPIC:` blocks, `GATES=` is `TOPICS=`, `KC_GATE_CHECKLIST_ROOT` is `KC_TOPIC_CHECKLIST_ROOT`
- Depends on `kc-handbook` ^1.0.0

# Changelog

## 1.2.3

- QA is no longer called a walk: `QA=`, `qa:` and `qa-item:` lines from select-topics.sh (the readers still take the older keys), "allow QA" and "stop QA" count only as a whole typed message, "skip QA" as before (the older phrases still work); the QA flag asks an older kc-process with `walks`; script and receipt file names are unchanged

## 1.2.0

- A topic report lists passed boxes on one `PASSED:` line and boxes that don't apply on one `NOT APPLICABLE:` line; only problems are written out, and a sweep keeps its receipt
- New `save-topic-blocks.sh` saves each reviewer's block from its transcript, so the session retypes none
- A correctness §B10 box that sets a place aside as out of scope or for later is refused
- A review round's lock is found wherever its folder is, and new `report-locked-change.sh` says after each call when the files under review changed, however they were edited; `review-lock.sh set-aside` saves those edits as a patch and puts the content back
- New `list-screens.sh`: the screens a change reaches, how to open each and the data that shows it, prepared while the review runs; a recheck lists only what the fix changed
- A call inside braces (`{formatPrice(item)}`) counts as a use in `check-walk-receipt.sh`
- Words another session relayed no longer count as typed by the person

## 1.1.3

- Reverts 1.1.2: `review-guides.sh` is gone; project-conventions again reads only the repo's `.claude/review-conventions.md`, as before 1.1.2

## 1.0.3

- `verify-topic-blocks.sh` re-runs every sweep a graded topic lists and checks each receipt's count and per-hit verdicts; the walk surface is picked by `qa-surface.sh` from the changed path or the repo's committed `.claude/qa-surfaces.txt`, asked of the person only after a failed try; a `walk <surface> <command>` line there is printed by `select-topics.sh` as `walk-command:`, so the walker runs it
- New `build-review-report.sh`: after `verify-topic-blocks.sh` passes it prints the head and verdict line, the topic table and every finding with the ids of the FAIL boxes that cite its line; a finding leaves the report only through `<round-dir>/dropped.txt` with a reason. it also saves the verification record, so `code-review` Step 2.8 runs it in place of `verify-topic-blocks.sh` and Step 4 puts its output in the report unchanged- `trace-uses.sh`, `verify-topic-blocks.sh` and `select-topics.sh` run when a sandboxed shell is denied the system temp folder (scratch folder beside the diff, or none)
- Depends on `kc-handbook` ^1.0.1

## 1.0.2

- `guard-review-walk.sh` also holds a reviewer dispatch (`kc-reviewer:reviewer`, or the fallback agent told to read `agents/reviewer.md`) while a required walk has no passing receipt, so the walk comes before any topic is graded; a diff with nothing to walk is never held. It finds the review from the folder the command or prompt names, so a session started outside the repo is held too, and checks every review folder it names; one `Bash|Agent|Task` matcher runs it

## 1.0.0

- Created from `kc-gates`: `code-review` and `post-review`, the review scripts (`gather-review`, `select-topics`, `trace-uses`, `verify-topic-blocks`, `verify-topic-receipts`, `check-topic-citations`, `check-topic-fixes`, the report and draft checks, `review-mode`, `review-threads`, `scope-facts`, `pass-size`, the comment payload builder) and the guard on GitHub posts
- One `reviewer` agent replaces the 12 per-topic agents, their template, their build script and the verification agent: it grades the topics it is given, one `TOPIC:` block each; `review-mode.sh` only picks one dispatch per topic or one for all
- `verify-topic-blocks.sh` output is the verification record in every round; `guard-review-walk.sh` holds it back while the walk receipt fails
- `GATE:` blocks are `TOPIC:` blocks, `GATES=` is `TOPICS=`, `KC_GATE_CHECKLIST_ROOT` is `KC_TOPIC_CHECKLIST_ROOT`
- Depends on `kc-handbook` ^1.0.0
- `verify-topic-blocks.sh` fails a code diff whose testing block has no `tests: <command> exit 0` line, or has a non-zero one, saying to fix the test load first; `code-review` Step 1 runs the listed tests and fixes a load error before any finding, and takes a ticket link or key (reviews each open PR)
- `reviewer` checks that something it calls missing is really missing before it reports it


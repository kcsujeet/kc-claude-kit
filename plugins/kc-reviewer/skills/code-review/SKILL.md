---
name: code-review
description: "Topic-based code review of a PR, branch, ticket or changes in any repo: the reviewer agent grades each topic, one PASSED/FAILED result in chat. Use on \"review this PR\", \"review my branch\", \"review ABC-123\" or a ticket link, \"is this clean\", \"good to merge\", a bare PR URL or branch."
---


# Reviewing code

Orchestrate the `kc-reviewer:skeptic` and `kc-reviewer:reviewer` agents over a diff and report one PASSED or FAILED verdict in chat. The topics' rules live in the `kc-handbook` topic skills; how a topic is graded lives in `${CLAUDE_PLUGIN_ROOT}/agents/reviewer.md`. Run every script from the target repo's root. The full wording of each step and rule is in `${CLAUDE_PLUGIN_ROOT}/skills/code-review/references/detail.md`: read the detail of each step and box that applies before acting; a file under ~200 lines, read whole.

## Step 1: gather context

- Input: a PR, a branch, or a ticket (a tracker link or a key such as `ABC-123`). For a ticket, list its open PRs with `gh search prs <key> --state open` (`--repo <owner/name>` per repo it touches) and run this skill for each; report one section per PR.

1. Diff: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/gather-review.sh" <num>` for a PR, or `gather-review.sh --branch [<base>]` for a local branch. It saves `review.diff` and `changed-files.txt` and prints `meta.env` (`HEAD_SHA`, `DIFF_FILE`, `CHANGED_FILES`).
2. When `meta.env` has `FETCH=`, run that command so topics can read files at the head SHA.
3. On a PR, run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/scope-facts.sh" <num>`: author, other open PRs, body, linked issues.
4. On a re-review `gather-review.sh <num>` saves only the delta (`SINCE=`). Then run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-threads.sh" <num> --mine <login>` and classify each author reply: commit SHA (verify the whole class), reasoned push-back (surface it, never re-post over it), no reply (re-raise).
5. Uses: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/trace-uses.sh" "$DIFF_FILE" > <review-dir>/uses.txt` (`--also <dir>` for a sibling repo). Run the tests it lists (and the changed tests' own command): they must run. A test command that fails to load is fixed first; no finding is given while it errors. Record `tests: <command> exit 0` in the testing block (`verify-topic-blocks.sh` fails a code diff without it).
6. Read each changed file whole at the head with Read (in chunks when long), not only the diff or a sweep's hits; name each with its line count on the §G12 line.

### Scope checks

7. Tick §G1 to §G5 and §G12 yourself and write them as a `SCOPE:` block in the `BOXES:` shape of Step 2.

## Step 2: select the topics, run the skeptic, dispatch the reviewer

1. Select by script, never by judgment (while the skeptic runs: only tests, `uses.txt`, briefs, walk prep §G8): `bash "${CLAUDE_PLUGIN_ROOT}/scripts/select-topics.sh" "$DIFF_FILE" "$CHANGED_FILES"`. It prints `TOPICS=`, a reason per topic, and `WALK=` (the walk is Step 5). On a later round (the delta of the author's own fixes) add `--later-round`.
2. Skeptic first: one `kc-reviewer:skeptic` Agent call given `HEAD_SHA`, `DIFF_FILE`, `CHANGED_FILES` and the repo root, nothing of the author's. Save its block (item 5); `bash "${CLAUDE_PLUGIN_ROOT}/scripts/skeptic-units.sh" check <round-dir>/skeptic.txt "$DIFF_FILE" <repo-root>` must pass. Its findings go under **Skeptic:** (detail.md says what waits on them).
3. Lock the repo (`bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-lock.sh" start <round-dir> <repo-root>`, §G13), then one `kc-reviewer:reviewer` Agent call per topic, all in one message.
4. Give each the skeptic's inputs and its topic, and put the block format first in every brief (`## Output` of `${CLAUDE_PLUGIN_ROOT}/agents/reviewer.md`); add `uses.txt` for correctness and `units.txt` for simplicity. This session grades no topic itself.

| Topic | Dispatch note |
|-------|---------------|
| naming, clarity, structure, simplicity, correctness | always |
| datetime | an added code line has date or time code |
| react | a `.jsx`/`.tsx` file changed or a changed module imports React |
| rails | a Ruby, rake, Gemfile or `db/` file changed |
| i18n | a locale file changed or an added code line calls a translation |
| testing | always; PASS (N/A) when no behavior or test file changed |
| security | a non-test file adds code (unknown extensions included); N/A on a later round's rename-only delta |
| performance | a non-test file adds code (unknown extensions included); N/A on a later round's rename-only delta |
| type-safety | an added line in a typed file casts, uses `any`, asserts non-null or suppresses a type check |
| error-handling | an added line raises, rescues, catches, logs or returns an error |
| dependencies | a package manifest or lockfile changed |
| (every row) | "code" is any file but prose and data (`.md .txt .json .yml/.yaml` except `.github/workflows/`, `.csv`), lockfiles, images, locale files and test fixture folders; heredoc bodies in shell files are never code |
| project-conventions | the repo has `.claude/review-conventions.md` |

5. Save every returned block with `bash "${CLAUDE_PLUGIN_ROOT}/scripts/save-topic-blocks.sh" <round-dir> <agent id>...` (the skeptic's too); never type one out again. A failed block goes back to its own reviewer, regraded on the same saved diff, never a new round 1.
6. Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/build-review-report.sh" [--later-round] <round-dir> <repo-root>` and `bash "${CLAUDE_PLUGIN_ROOT}/scripts/verify-topic-receipts.sh" <round-dir>`. Fix every line they print. `build-review-report.sh` runs `verify-topic-blocks.sh` and saves its passing output to `verdicts/verification.txt`, the verification record, every round: no agent. A pass lifts the lock. What it prints after that is the report's findings part (Step 4).
7. An agent type that does not exist: dispatch `general-purpose` told to follow its file in `${CLAUDE_PLUGIN_ROOT}/agents/`; report the fallback.

- A block lists passed boxes by id (`PASSED:`, `NOT APPLICABLE:`) and writes out failures and sweep receipts (`BOXES:`, `FINDINGS:`); a skipped box fails.

## Step 3: verify every finding

1. Re-read each cited `file:line` at the head SHA; check every file a finding names.
2. Measure a behavior claim against the real module, not a mock.
3. Drop a finding that fails any check by writing `<path>:<line><TAB><reason>` to `<round-dir>/dropped.txt`; the report script prints it on a `Dropped:` line. No other way takes a finding out of the report.
4. Walk each proposed fix against every topic's checklist and its uses (`trace-uses.sh --symbols <names>`).
5. Judge what the scripts cannot, from the blocks and the diff: the verification boxes §V4, §V5, §V6, §V8, §V9, §V10 and §V11 (`references/verification-detail.md`).
6. Mark a finding that only refuses too much `(fails safe)`; it still fails its topic.

## Step 4: aggregate and report

1. PASSED only when every topic is `PASS` or `PASS (N/A)` and `SCOPE:` has no FAIL box. One finding fails its topic and the review.
2. A box the project-conventions topic lists as overridden (§X3) is reported as overridden, not failed.
3. Run `build-review-report.sh` again after any drop (Step 2.6). It prints the head line, the topic table, every finding with the ids of the boxes that fail on its line, and the `Dropped:` lines.
4. The report is `### Review: <title>`, the script's head line, your `Does it work` and `Approach`, the rest of the script's output unchanged, then `Checklist` and `Overall`. Never write, reword, merge or leave out a finding line yourself: change the topic block or `dropped.txt` and run the script again. No em dash, no paragraphs; 🔴 must-fix, 🟠 should-address, 🟡 low (chat only).
5. Run `check-review-report.sh` and `check-report-findings.sh` on the whole report; `guard-github-post.sh` runs them again on a post.
6. Post nothing to GitHub: the review ends in chat.

## Step 5: QA walk, after the review is settled

1. When `WALK=required`, walk once, with nothing open, after `qa-flag.sh` turns it on (§G8 detail); the person may skip it.
2. Walk each `walk-item` (its screens: `list-screens.sh`), every state and audience; save `walk-receipt.tsv`, one "after" shot per flow (§G8). `bash "${CLAUDE_PLUGIN_ROOT}/scripts/check-walk-receipt.sh" <select-topics output> <walk-receipt.tsv>` must pass before posting or hand-off.
3. A walk finding is a finding; on your own change it is fixed and settled in `final.txt`.

```
### Review: <PR title>
**Head:** `<short-sha>` (re-review: `since <short-sha>`) · **Verdict:** ✅ PASSED | ❌ FAILED (<n> topic(s) failing)

**Does it work / what can it break**
- Measured: <before -> after>, or `not measured: <why>`.
- Uses: <n> names, <n> uses, <n> break, <n> change; <n> tests run, <n> failed.

**Approach:** <the simpler design and the findings it replaces, or "no simpler shape found: <alternative weighed>">.

**Topic status:** one row per topic, every round: | naming | ✅ PASS / ❌ FAIL / ⚪ N/A | ... clarity, structure, simplicity, datetime, react, rails, i18n, testing, correctness, security, performance, type-safety, error-handling, dependencies, project-conventions, verification

**Skeptic:** (only when it has findings)
- 🔴 `<file>:L<n>` (§SK<n>) <delete|reuse|move|simplify|untangle>: <issue>. <fix>.

**<Topic>:** (only topics with findings)
- 🔴 `<file>:L<n>` (§<box ids>): <issue>. <fix>. (non-blocking) (fails safe)

**Checklist:** Always; Scope; one line per trigger group (a receipt or `n/a, diff does not touch X`); Walk; Integrity
- Always: <files read at sha, findings cite file:line + sha, nothing posted>.
- Scope: <§G1-§G5 and §G12 results>.
- Walk: <`WALK=not-required`, or one line per walk-item (states, audiences, screenshot per flow); with the public-path reason, also signed out and each replayed write>.
- Integrity: <n> fixes re-checked; <n> rewrites checked; <n> findings, <n> verified, <n> dropped, <n> fail safe.

Dropped: `<file>:L<n>` (§<box ids>) <finding> Reason: <reason>.
**Overall:** <one sentence; if FAILED, what must change>.
```

- The Topic status table is mandatory. Report ✅ PASSED with one line when the whole PR is clean.

## Rules that hold in every step

- One failed box is a finding; one finding fails its topic and the review. Never "looks good with nits".
- Question the approach before the lines (§G5), and apply DRY, YAGNI and KISS to every diff.
- Check a convention against 2-3 files in the repo before citing it; drop what you cannot confirm, never what you confirmed.
- A sweep is complete: every hit gets a `file:line` verdict, none piped through `head`.
- A finding asks for the whole fix in one comment: every place with the same case. The same bug elsewhere is never out of scope (correctness §B10, held by `verify-topic-blocks.sh`).
- A finding about a screen is seen in the running app; a bug is reproduced.
- A contested call is settled once and written to `.claude/review-conventions.md`.
- A locale diff needs the per-key audit table; a pre-existing problem is flagged once, only when the change touches it.
- "Matches the existing pattern" is a yellow flag, not a pass.

## Checklist

- [ ] Tick each box, then say PASS, FAIL (file:line) or N/A (why).

- [ ] §G1 Not stacked: `scope-facts.sh` listed the author's other open PRs; a 30+ file diff or another branch's commits stops the review and suggests a rebase. (N/A: local diff, no other PR)
- [ ] §G2 The diff does only what its title and description say; out-of-scope work is one finding asking to split the PR. (N/A: never)
- [ ] §G3 Every linked issue was read and every linked design walked through each state the diff changes; each stated constraint is checked. (N/A: no linked issue)
- [ ] §G4 A diff of 35KB or more was read from the saved file in offset/limit chunks, every chunk. (N/A: read whole)
- [ ] §G5 Approach questioned first: goal in one line, one other way compared, the 16 design dimensions graded on the diff (detail.md §G5); a materially simpler way leads. (N/A: never)
- [ ] §G6 Under the title, `**Does it work / what can it break**` has before and after numbers (or `not measured: <why>`) and the `Uses:` line. Held by `check-review-report.sh`. (N/A: never)
- [ ] §G7 Every `path:line` finding in `verdicts/*.txt` is in the report or on a `Dropped:` line. Held by `check-report-findings.sh`. (N/A: never)
- [ ] §G8 QA walked once, after the review is settled: every state, audience, entry and first use; one "after" shot per flow. Held by `guard-review-walk.sh`. (N/A: `WALK=not-required`)
- [ ] §G9 The PR description is short and readable: what changed and why, how to test, evidence; no process notes, no word counts, no restating the diff. (N/A: never)
- [ ] §G11 The skeptic ran first and passed `skeptic-units.sh check`; then one reviewer dispatch per topic; this session graded none. (N/A: never)
- [ ] §G13 The repo stayed locked and unedited until the round closed, later than the reviewers' return; its reviewer regraded a failed block. Held by `report-locked-change.sh`. (N/A: never)
- [ ] §G12 Every changed file was read whole at the head, not only searched: the `SCOPE:` line names each with its line count. Held by `verify-topic-blocks.sh`. (N/A: never)
- [ ] §G10 Screenshots and a walkthrough video are in the PR description, attached as §H9 says. (N/A: the branch changes no file people see rendered)

- Full wording of each box, and the hard rules, output examples and iteration notes: `references/detail.md`.

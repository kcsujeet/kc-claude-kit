---
name: code-review
description: "Topic-based code review of a PR, branch, ticket or changes in any repo: the reviewer agent grades each topic, one PASSED/FAILED result in chat. Use on \"review this PR\", \"review my branch\", \"review ABC-123\" or a ticket link, \"is this clean\", \"good to merge\", a bare PR URL or branch."
---


# Reviewing code

Orchestrate the `kc-reviewer:skeptic` and `kc-reviewer:reviewer` agents over a diff and report one PASSED or FAILED verdict in chat. The topics' rules live in the `kc-handbook` topic skills; how a reviewer works lives in `${CLAUDE_PLUGIN_ROOT}/agents/reviewer.md`. Run every script from the target repo's root. The full wording of each step and rule is in `${CLAUDE_PLUGIN_ROOT}/skills/code-review/references/detail.md`: read the detail of each step and box that applies before acting; a file under ~200 lines, read whole.

## Step 1: gather context

- Input: a PR, a branch, or a ticket (a tracker link or a key such as `ABC-123`). For a ticket, list its open PRs with `gh search prs <key> --state open` (`--repo <owner/name>` per repo it touches) and run this skill for each; report one section per PR.

1. Diff: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/gather-review.sh" <num>` for a PR, or `gather-review.sh --branch [<base>]` for a local branch. It saves `review.diff` and `changed-files.txt` and prints `meta.env` (`HEAD_SHA`, `DIFF_FILE`, `CHANGED_FILES`).
2. When `meta.env` has `FETCH=`, run that command so topics can read files at the head SHA.
3. On a PR, run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/scope-facts.sh" <num>`: author, other open PRs, body, linked issues.
4. On a re-review `gather-review.sh <num>` saves only the delta (`SINCE=`). Then run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-threads.sh" <num> --mine <login>` and classify each author reply: commit SHA (verify the whole class), reasoned push-back (surface it, never re-post over it), no reply (re-raise).
5. Uses: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/trace-uses.sh" "$DIFF_FILE" > <review-dir>/uses.txt` (`--also <dir>` for a sibling repo). Run the tests it lists (and the changed tests' own command): they must run. A test command that fails to load is fixed first; no finding is given while it errors.
6. Read each changed file whole at the head with Read (in chunks when long), not only the diff or a sweep's hits (§G12).

### Scope checks

7. Check §G1 to §G5 and §G12 yourself. A box that fails is said in **Overall**, and the review does not pass.

## Step 2: the skeptic, then the reviewers

1. Select by script, never by judgment: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/select-topics.sh" "$DIFF_FILE" "$CHANGED_FILES"`. It prints `TOPICS=`, a reason per topic, a `reviewer: <name>: <topics>` line per dispatch and `QA=` (Step 5).
2. Skeptic first and alone: one `kc-reviewer:skeptic` Agent call given `HEAD_SHA`, `DIFF_FILE`, `CHANGED_FILES` and the repo root, nothing of the author's. Save its report (item 5). On your own change, apply what it reports and gather the round again; on someone else's, its findings go in the report.
3. Lock the repo (`bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-lock.sh" start <round-dir> <repo-root>`, §G13), then one `kc-reviewer:reviewer` Agent call per `reviewer:` line, all in one message.
4. Give each its name, its topics, the skeptic's inputs and every repo root the change spans. `bugs-1` and `bugs-2` get the same inputs, neither told of the other; add `uses.txt` for them and the mutation output for `rules`. This session grades nothing itself.
5. Save every report with `bash "${CLAUDE_PLUGIN_ROOT}/scripts/save-review-reports.sh" <round-dir> <agent id>...` (the skeptic's too); never type one out again.
6. Close the round: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/check-review-round.sh" <round-dir> <repo-root> [<other-root>...]`. It lifts the lock and writes `verdicts/verification.txt`; a problem it prints goes back to that reviewer on the same diff.
7. An agent type that does not exist: dispatch `general-purpose` told to follow its file in `${CLAUDE_PLUGIN_ROOT}/agents/`; report the fallback.

## Step 3: verify every finding

1. Re-read each cited `file:line` at the head SHA; check every file a finding names.
2. Measure a behavior claim against the real module, not a mock.
3. Drop a finding that fails any check by writing `<path>:<line><TAB><reason>` to `<round-dir>/dropped.txt`. No other way takes a finding out of the report.
4. Walk each proposed fix against every topic's checklist and its uses (`trace-uses.sh --symbols <names>`).

## Step 4: report

1. PASSED only with no finding and no failing scope box.
2. Run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/build-review-report.sh" <round-dir>`. It prints the head line, the findings by reviewer and the `Dropped:` lines.
3. The report is `### Review: <title>`, the script's head line, your `Does it work` and `Approach`, the rest of the script's output unchanged, then `QA` and `Overall`. Never write, reword, merge or leave out a finding line yourself: change `dropped.txt` and run the script again. No em dash, no paragraphs; 🔴 must-fix, 🟠 should-address, 🟡 low (chat only).
4. Run `check-review-report.sh` and `check-report-findings.sh <round-dir>/verdicts` on the whole report; `guard-github-post.sh` runs them again on a post.
5. Post nothing to GitHub: the review ends in chat.

## Step 5: QA, after the review is settled

1. When `QA=required`, test once, with nothing open, after `qa-flag.sh` turns it on (§G8 detail); the person may skip it.
2. Test each `qa-item` (its screens: `list-screens.sh`), every state and audience; save `walk-receipt.tsv`, one "after" shot per flow (§G8). `bash "${CLAUDE_PLUGIN_ROOT}/scripts/check-walk-receipt.sh" <select-topics output> <walk-receipt.tsv>` must pass before posting or hand-off.
3. A QA finding is a finding; on your own change it is fixed and settled in `fixes.txt`.

```
### Review: <PR title>
**Head:** `<short-sha>` (re-review: `since <short-sha>`) · **Verdict:** ✅ PASSED | ❌ FAILED (<n> finding(s))

**Does it work / what can it break**
- Measured: <before -> after>, or `not measured: <why>`.
- Uses: <n> names, <n> uses, <n> break, <n> change; <n> tests run, <n> failed.

**Approach:** <the simpler design and the findings it replaces, or "no simpler shape found: <alternative weighed>">.

**Skeptic:** / **Bugs 1:** / **Bugs 2:** / **Rules:** (only with findings, as the script prints them)
- 🔴 `<file>:L<n>` (<topic>): <what goes wrong and when>. <fix>. (found by both)

**QA:** <`QA=not-required`, or one line per qa-item (states, audiences, screenshot per flow); with the public-path reason, also signed out and each replayed write>.

Dropped: `<file>:L<n>` (<topic>) <finding> Reason: <reason>.
**Overall:** <one sentence; if FAILED, what must change>.
```

## Rules that hold in every step

- One failed box is a finding; one finding fails the review. Never "looks good with nits".
- Question the approach before the lines (§G5), and apply DRY, YAGNI and KISS to every diff.
- Check a convention against 2-3 files in the repo before citing it; drop what you cannot confirm, never what you confirmed.
- A sweep is complete: every hit is judged, none piped through `head`.
- A finding asks for the whole fix in one comment: every place with the same case. The same bug elsewhere is never out of scope (correctness §B10).
- A finding about a screen is seen in the running app; a bug is reproduced.
- A contested call is settled once and written to `.claude/review-conventions.md`.
- A pre-existing problem is flagged once, only when the change touches it.
- "Matches the existing pattern" is a yellow flag, not a pass.

## Checklist

- [ ] Tick each box, then say PASS, FAIL (file:line) or N/A (why).

- [ ] §G1 Not stacked: `scope-facts.sh` listed the author's other open PRs; a 30+ file diff or another branch's commits stops the review and suggests a rebase. (N/A: local diff, no other PR)
- [ ] §G2 The diff does only what its title and description say; out-of-scope work is one finding asking to split the PR. (N/A: never)
- [ ] §G3 Every linked issue was read and every linked design tested through each state the diff changes; each stated constraint is checked. (N/A: no linked issue)
- [ ] §G4 A diff of 35KB or more was read from the saved file in offset/limit chunks, every chunk. (N/A: read whole)
- [ ] §G5 Approach questioned first: goal in one line, one other way compared, the 16 design dimensions graded on the diff (detail.md §G5); a materially simpler way leads. (N/A: never)
- [ ] §G6 Under the title, `**Does it work / what can it break**` has before and after numbers (or `not measured: <why>`) and the `Uses:` line. Held by `check-review-report.sh`. (N/A: never)
- [ ] §G7 Every finding in `verdicts/*.txt` is in the report or on a `Dropped:` line. Held by `check-report-findings.sh`. (N/A: never)
- [ ] §G8 QA tested once, after the review is settled: every state, audience, entry and first use; one "after" shot per flow. Held by `guard-review-walk.sh`. (N/A: `QA=not-required`)
- [ ] §G9 The PR description is short and readable: what changed and why, how to test, evidence; no process notes, no word counts, no restating the diff. (N/A: never)
- [ ] §G11 The skeptic ran first and alone; then one dispatch per `reviewer:` line, at once; this session graded none. (N/A: never)
- [ ] §G13 The repo stayed locked and unedited until `check-review-round.sh` closed the round. Held by `report-locked-change.sh`. (N/A: never)
- [ ] §G12 Every changed file was read whole at the head, not only searched. (N/A: never)
- [ ] §G10 Screenshots and a walkthrough video are in the PR description, attached as §H9 says. (N/A: the branch changes no file people see rendered)

- Full wording of each box, and the hard rules, output examples and iteration notes: `references/detail.md`.

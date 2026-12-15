# Code review detail

The full text of `SKILL.md` before it was cut to steps, moved verbatim (`## ` headings are now `### `). Read the section a step or box points to.

- This skill reviews a diff against a fixed set of quality topics, plus any repo-specific conventions the target project declares for itself. It is the orchestrator: it gathers the diff, checks scope, dispatches the reviewer agent, and aggregates its verdicts. The rules each topic is graded against live in the `kc-handbook` plugin's topic skills; the reviewer is this plugin's agent.

- The correctness topic hunts bugs on every diff. The other topics catch what slips through a regular review: convention drift, code placed in the wrong layer, duplicated logic that already exists somewhere else, and code that takes three readings to understand.

### Hard rules

- **Failing even ONE checklist item is worth raising.** Many rules are expressed as a checklist of failure modes (e.g. a ternary rule listing nested / long / multi-line / non-trivial-branch as independent failure modes). A code item that trips a *single* box is a finding. Do NOT wait for two or three boxes to fail, and do NOT decide "it's only one of the conditions, that's fine." Walk each box independently and raise on the first failure. (Severity still calibrates per the rubric below; "worth raising" can be a 🟡, but it gets raised.) The recurring miss is pattern-matching a rule to its example domain, e.g. reading a "ternary" rule as "JSX ternaries only" and skipping a multi-line *value* ternary, so apply each checklist to every matching construct, not just the ones that look like the example.
- **Question the approach before the lines.** Before any line-level finding, read the goal (the linked issue, the description) and the diff as a whole, and ask whether this is the simplest way to get that result. Assume a simpler shape exists and look for it (one mechanism where the diff runs two side by side, the step that already knows a value reporting it instead of a later pass recomputing it, an existing tool, doing less). A line-by-line review of the wrong design is a polished wrong design: it hands the author fifteen fixes to code that should be deleted. See §G5.
- **Apply DRY, YAGNI, and KISS as a standing lens on every diff, not just the specific checklists.** Evaluate every change against three questions and surface a finding whenever the answer is "no", with the same any-finding-fails weight as any other rule:
  - **DRY**: is any logic, value, literal, or markup duplicated that should be a single source? A copied block, a re-declared constant, a re-implemented helper.
  - **YAGNI**: is there speculative or unused code? Unused params/props, an abstraction with a single caller built for a hypothetical second one, config options nothing passes, dead branches, a generality the diff doesn't use.
  - **KISS**: is there a materially simpler equivalent? A lookup object beating nested conditionals, an early return beating nesting, an existing util/stdlib call beating a hand-roll, fewer moving parts for the same behavior.
  These are first-class smells, not stylistic extras. Surface them with evidence and let the user judge (per the confirmed-findings rule); never withhold a confirmed one because you decided the complexity was "probably needed".
- **Never post anything to GitHub on your own.** No `gh pr review`, no `gh pr comment`, no `gh api` writes. Output stays in chat. The plugin's hook blocks unapproved GitHub review writes.
- **Verify conventions against the codebase before flagging.** Do not cite a "convention" from memory. Before saying "this codebase does it like X", grep the repo and confirm there are at least 2-3 existing examples of X. Cite the example file paths in your finding.
- **Before flagging, confirm it's actually a deviation, not a misread.** Some things look wrong in isolation but are the house style when you grep. Grep to confirm the thing genuinely deviates from how the codebase does it, and cite the evidence. This check is about ACCURACY (don't raise a non-issue based on a misunderstanding); it is NOT a license to suppress. Once something genuinely deviates from a rule, you surface it; see the next two rules.
- **Report what you can confirm; drop what you cannot.** A finding you cannot confirm (a possible bug you could not trace, a judgment call you cannot back with evidence from the code or docs) is dropped, not softened into a "maybe". A confirmed violation of a checklist box is never dropped or softened: whether it is acceptable is the user's (and the PR author's) call, not yours, so "intentional", "defensible", "matches the neighbors" or "low-value" is still never a reason to withhold one. Those words may be added as descriptions for the human's benefit.
- **Any finding fails its topic. There is no finding that "still passes."** A topic is PASS only when nothing is found in it; the moment one thing is found, that topic is FAIL and the overall verdict is FAILED. Severity labels (🔴/🟠/🟡, issue/suggestion/nitpick) calibrate only the *weight communicated to the author*; they do NOT affect whether the finding is reported or whether the topic passes. A single 🟡 nitpick fails its topic and therefore the review. Report FAILED plainly; never round up to "looks good with minor nits."
- (Self-review parallel: when reviewing *my own* work, precedent never excuses a violation either; the same confirmed-findings bar applies before I call work done.)
- **A round reviews one version of the code.** Do not change the code under review while its topics run, and never carry a PASS onto code that changed after the topic saw it. Fixes written after a round are reviewed as the next round, on the fixes alone plus every use of what they changed, never the whole diff again, each round's fixes smaller than the last and at most two rounds.
- **A duplication finding on a one- or two-line expression is answered inline.** The fix never adds a file, hook or helper for a plain expression (`kc-reviewer:skeptic` §SK2); it leaves the expression inline at each site or reuses a unit that already exists.
- **A contested call is settled once and recorded in the repo.** A call is contested when two topics' fixes for one construct conflict, or a finding reverses a call an earlier round or run made on the same construct. A code-style conflict is yours: take the fix with the fewest moving parts and say so. Only a product, scope or irreversible call is the user's, asked in plain words (`guard-ask-product-only.sh`). Either way write the answer to the repo's `.claude/review-conventions.md`, so the next run in that repo holds the code to it instead of deciding again:
  - When the file is missing, create it: a short header saying it holds calls the owner settled, which win over the built-in rules; `## Rules`, with the call as `### R<n>` (the rule as a do or don't, what fails it, an example path or snippet); and `## Checklist`, with one box per rule ending in its N/A condition. The project-conventions topic walks those boxes.
  - When it exists, add the next `R<n>` and its box, and leave the rules already there alone.
  - Say in the report which rules were added, and leave the file for the user to commit.
- **When a rule lists examples, examples are illustrations, never an exhaustive boundary.** State the principle first, examples second, explicitly labeled as illustrations. Apply the rule to *every* item in the diff that matches the principle, including items not in the example list. If you find yourself thinking "this item isn't in the listed examples so the rule doesn't apply," you're misreading the rule. This applies BOTH when reading rules (don't narrow to the listed examples) AND when writing rules (don't frame a rule around a specific domain when the principle is general).
- **Brevity is a hard rule on every surface: chat findings, drafted comments, and replies.** Length is the most consistently violated rule in this skill. Every unit of output has a budget, and a sentence past it must earn its place: **a chat finding is one line**, **a drafted comment is one to three sentences**, **a reply accepting feedback is one sentence plus the commit SHA**. A drafted `suggestion` carries one brief reason inside its budget. Prose that restates the rule, justifies a change the reader already asked for, re-describes what a linked commit shows, or over-justifies a finding past that one reason does NOT earn its place; cut it. If the reader needs more of the why, they will ask. Count before you show: an over-budget unit is a rewrite *before* the user sees it, never after they ask you to shorten it.
- **No em dashes (U+2014) in any output.** Not in the chat report, verdict blocks, drafted comments or replies. Use a period, comma, colon or parentheses instead.
- **A pre-existing problem is flagged at most once, and only when it intersects the change.** Code the diff did not touch is not the author's to fix in this PR. When an untouched line interacts with a changed one (the change calls into it, extends it, or depends on its behavior), raise it once, briefly, marked `pre-existing: path:line`; otherwise leave it out. A violation the diff copies or moves is not pre-existing: it is the diff's own (see "Matches the existing pattern" below).
- **Read the actual changed code yourself** with the `Read` tool, after fetching the diff. Topic verdicts are a starting point: the specific issues live in specific lines and you need to see them to call them out usefully.
- **A finding about a screen is seen, and a bug is reproduced, before it is reported.** A finding on a component, template or stylesheet says what a person sees, so it is checked in the running app and captured; a finding that says something is broken is shown broken by a test, a request or a capture. One not yet checked is reported as unchecked, never as a finding. Examples: a field limit that cuts off real input, a margin that never applies, a card that shows in the wrong state, a header a guest request can still read.
- **A topic finding is a lead, not a fact. Verify every one before it reaches the user.** Topics apply a real rule to the wrong line, cite a file that does not hold what they claim, miscount, or assert behavior nobody ran. Before a finding enters the report, tick all four: (a) re-read the cited `file:line` at the head SHA and confirm it holds what the finding says; (b) when the finding names several files, check each one, not only the first; (c) when it asserts behavior, measure it rather than relaying the topic's reasoning; (d) confirm the measurement ran against the real module, not a global test mock or stub. A finding failing any box is dropped by a line `<path>:<line><TAB><reason>` in `<round-dir>/dropped.txt`, which `build-review-report.sh` prints on a `Dropped:` line; it is never omitted silently, and no other way takes it out of the report. The same bar applies to a finding you produced yourself, and to your own wording of a topic's finding: the words in the report line are what gets checked, so a claim the rewording adds or sharpens (a topic's "calls the helper twice" turned into "parses the file twice") is checked against the code before it goes in.
- **A sweep is complete or it did not happen.** Every hit a sweep prints gets its own `file:line` verdict. Never pipe a sweep through `head` or `tail`, take the "first N", sample, or stop reading at the first find: the hit count must equal the verdict count. A sampled sweep fails its box exactly like a sweep never run, because the line nobody read is where the miss is.
- **Any fix proposed must itself pass every rule, of every topic, and break nothing.** A suggestion is code the author will write because we asked, so it gets the bug check our own change would. Before a suggested change goes into a finding (yours or a topic's), whether written as code or in words, walk it against all the checklists, not only the rule that surfaced it, and list the uses of what it changes (`trace-uses.sh --symbols <names>`), each with a verdict. When it changes behaviour, list every state that reaches the changed line with its result before and after (correctness §B15): a state the fix is not for whose result moves means the suggestion introduces a bug, so rewrite it or drop it. A replacement that still holds a multi-line ternary, a conditional spread, a hand-rolled helper or a subject-less name like `isOn` is worse than no suggestion, because it launders the violation as the reviewer's own recommendation; a replacement that breaks another state is worse still, because the author ships it on the reviewer's word. A name, key, file or location a finding suggests is checked the same way: search the names already beside it (one a letter or a word apart from an existing one reads as a typo, `customerEmail` beside `customersEmail`), and check what would import from the suggested place (a data module importing from a view folder). Examples: a translation key suggested next to one that differs by an "s"; a helper suggested "next to the component" that a data hook then imports; a config key suggested that another setting already uses.
- **A finding asks for the whole fix, in one comment.** The author fixes what the comment names, so a finding that names one place or one symptom gets one place fixed, and the next round finds the rest. Before it is written, list every place in the diff with the same case (the same state handled in two components, the same field read by two queries) and the whole of what the broken rule asks (the wrapper the rule forbids, not only the helper inside it), and name them all. A finding that asks for a test names the break the test must catch, what the code would wrongly do ("shows the login address when a sending address is set"), not the line or branch to cover: a test written to cover a line can pass with the original bug still in. Examples: a failed-load state flagged on a status badge but not on the form field that shows the same record; a lookup asked out of a data wrapper the rule says should not exist, so the wrapper stays; "test the fallback" answered with a fixture where both values are the same, so swapping their order still passes.
- **Every behaviour the diff changes is walked on its QA surface before the verdict.** The script picks the surface from the changed code (email, migration, mobile, browser, API, terminal, unit), never the walker. When `select-topics.sh` prints `WALK=required` (any non-test source file changed; it prints one `walk-item: <path> surface: <surface>` per file), the reviewer has seen each changed behaviour themselves, so they can answer any question about the change without pointing at a topic. That includes a change the author made for another reviewer or a bot, and, on a re-review, every item of the delta, not only the findings the reviewer's own earlier round raised: a re-review that walked only its own earlier findings and skipped a change made for someone else is not finished. When `select-topics.sh` gives the public-path reason (`walk: public or guest path`), a signed-out visitor can reach the change, and only then the review also runs it as every audience that can reach it, signed out in a fresh browser profile included in the running app (replaying each write a link, callback or return URL triggers with another record's id and once more with the same id), before it writes the verdict. The report's Checklist carries the walk receipt: the audiences walked, what each saw, and what each write did on the replays. A review that printed `WALK=required` and has no receipt is not finished. The receipt is saved as `walk-receipt.tsv` beside `review.diff`, with one `env<TAB><the one command that brought the environment up><TAB><a request line showing the app answered>` line (never steps done by hand) and one line per `walk-item`: `<path>\t<what was seen>\t<its surface's evidence: capture path, `curl -si URL: resp.txt`, or `exit 0: run.txt`>\tstates: <a>; <b>; ...` (the fourth field lists every shape the changed output can take, such as `empty list; one long row; many short rows; landscape`, at least two, each walked; or `only state: <why>` when it has one); `check-walk-receipt.sh <select-topics output> <walk-receipt.tsv>` fails on an item with no line, nothing seen, other evidence or fewer than two states, and while it fails `guard-github-post.sh` refuses to post or approve that pull request's review; the walk is never offered as a choice. It runs once, after the review is settled (§G8): on your own change once the self-correct record for the content is clean (`guard-review-walk.sh` refuses a receipt written into a pass round before that), on a teammate's PR after the report. Reading a handler is not walking it: a public endpoint can pass every topic and still accept another record's id in its return URL. A walk that cannot be done on its surface here (no simulator, no mail catcher, the app will not start) is tried first, and its receipt line gives `blocked: <file holding the error>`; the check then fails with a message to show the person that error and ask how this kind of change is checked in this repo. Their answer goes in `.claude/qa-surfaces.txt` (`<glob> <surface>`, with `surface <name> <evidence kind>...` for a surface of the repo's own), so the question is asked once, and the item is walked that way. A line there naming no known surface fails the check; a change to the file is named in the report, line by line (`walk-config-changed:`).
- **This review is the only QA, for your own PR and someone else's.** There is no second walk. Walk it in the running app, for how it looks and whether a person can use it, with the project's QA rules, every state the change reaches (every shape its output can take, listed on the receipt's `states:` field), as every audience that reaches it: each role it serves, and signed out in a fresh browser profile for a page a visitor opens without an account. A `risk: public or guest path` line from `pass-size.sh` makes the signed-out walk required even when the change is about something else, since a shared component that gains a public use breaks for the visitor while every signed-in walk passes. A change nobody sees: run the specs that cover it and exercise the endpoint, job or admin screen it changed.
- **Evidence for the reviewer.** For a change a person sees, keep one "after" screenshot per distinct flow the change reaches (not one per state walked), and a "before" one where the change alters an existing screen and the issue's report doesn't show it. Say which flow each shows; on your own PR give them to the user for the description, on someone else's attach them to the review.
- **Cite line numbers, file paths, and head SHA** for every finding. Vague feedback is useless.
- **Locale diffs require a per-key audit table, never an aggregate grep, never your memory.** This is enforced by the i18n reviewer: if the diff touches translation/locale files, that agent must produce a per-key audit table (one row per new key, checking namespace placement, pluralization, naming, and duplication; see the `kc-handbook:i18n` skill's §I1) as its evidence, and a missing/incomplete table is a topic FAIL. You may NOT write any locale verdict, including "no new keys", "no issues this round", or silently dropping i18n from the checklist, without the table. An aggregate report ("greped N keys, all unique") is an automatic incomplete review: a direct-duplicate grep alone cannot catch a generic noun that belongs in a shared strings file, a count shown with no plural-aware key, or a key whose name doesn't match its own value. "It matches the neighbors" / "low-value" / "no new keys" are the three rationalizations that have caused this miss; none of them is valid without the table.

### Workflow: one reviewer agent

- The review is NOT a single inline pass. It is the `kc-reviewer:reviewer` agent grading the diff topic by topic, and this session aggregating its blocks into a single PASS/FAIL verdict. It runs **every time the skill is invoked**, a re-review included, and there is no "I already looked at this" shortcut for code a topic has not read. What a re-review reads is the code that is new: the commits the author pushed since the head reviewed last time (Step 1 gathers that delta on its own), with `select-topics.sh` run on that delta, so a topic the new commits don't need isn't graded. Reading the whole pull request again spends a full review to re-judge lines that already had one, and a second sampling of old lines finds things by chance, which sends the author a new list each round. A fix that brings a new violation is in the delta, so the reviewer still sees it. The whole diff is reviewed again only when the delta can't be made (the author rebased). A re-review is for someone else's new push; your own fixes are reviewed as later rounds (see "A round reviews one version of the code").

- **Why an agent instead of inline:** an inline reviewer silently skips checklist items ("low-value", "matches the neighbors", "no new keys"); this has been the repeated failure mode. A dedicated agent that grades one topic at a time and must return a per-box PASS/FAIL verdict has no other job to crowd it out, so it cannot quietly drop a box.

### Step 1: gather context (you, the orchestrator)

- [ ] Run the bundled scripts from the target repo's working directory; each prints what it gathered, so read its output rather than re-deriving it.

- **Diff, head SHA, changed files:** `bash "${CLAUDE_PLUGIN_ROOT}/scripts/gather-review.sh" <num>` for a PR, or `bash "${CLAUDE_PLUGIN_ROOT}/scripts/gather-review.sh" --branch [<base>]` for a local branch (base: `origin/HEAD`, then `main`, then `master`). It saves `review.diff` and `changed-files.txt` under `${TMPDIR:-/tmp}/kc-review-<sha>/` and prints `meta.env`: `HEAD_SHA`, `BASE`, `TITLE`, `DIFF_FILE`, `CHANGED_FILES`, and `PR` in PR mode. Branch mode adds `BASE_STALE=` when a local base is behind its upstream, so the diff holds merged work: gather again with the `--branch` ref it names. Every topic gets `DIFF_FILE` and `HEAD_SHA` from it; the sweep scripts run against `DIFF_FILE`.
- **A ticket as input:** a tracker link or key (`ABC-123`) names no diff. List the ticket's open PRs (`gh search prs <key> --state open`, once per repo it touches), review each as its own PR with its own review folder and record, and report one section per PR. When the search finds none, say so rather than reviewing a branch by guess.
- **Tests run before findings:** the tests `trace-uses.sh` lists and the changed tests' own command are run, and each run's command and exit code are written in the testing block as `tests: <command> exit 0`. A command that errors on load (missing dependency, import or syntax error) is not a result: fix the load, run again, and only then give findings; `verify-topic-blocks.sh` fails a code diff whose testing block has no such line or has a non-zero one.
- **Head checkout:** when `meta.env` has a `FETCH=` line, the working tree is not on the head commit. Run that command so the reviewers can read files at the exact head SHA via `git show <sha>:<path>`.
- **Scope facts (PRs):** `bash "${CLAUDE_PLUGIN_ROOT}/scripts/scope-facts.sh" <num>` prints the author, base, commit and file counts, the author's other open PRs, and each linked issue, saving the PR description (`pr-body.md`) and each issue body (`issue-<n>.md`) beside the diff. The §G1-§G3 boxes below are judged from it.
- **A re-review is a delta, by script.** `gather-review.sh <num>` looks up the last review you submitted on the pull request and, when the head has moved since, saves only what changed from the commit that review read: `meta.env` has `SINCE=`, and `DIFF_FILE` and `CHANGED_FILES` hold the delta, which every later step uses. When it prints `SINCE_SKIPPED=` with "run the FETCH command", run it and gather again; with a rebase, the files hold the whole diff: review that, and say so in the report. Pass `--since <sha>` to name the commit yourself, or `--whole` when the user asks for the whole pull request again.
- **On a re-review, also read the reply threads on your previous comments:** `bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-threads.sh" <num> --mine <your-login>` (login: `gh api user --jq .login`) prints every thread, root then replies, and marks the threads you started and whether the author replied after your last comment. For every carried-over finding, classify the author's reply before re-raising it:
  - **A commit SHA** = "fixed in `<sha>`". Verify it against head, and verify the WHOLE class, not just the examples you named. A common pattern: the author fixes the exact items you listed but leaves the rest of the same class; the finding is still open, but re-frame it as "the named ones are done; the same applies to the rest", not as if nothing changed. A fix for a bug, and a test added because a comment asked for one, is checked by putting the bug back (revert the fixed line, swap the two values, drop the guard) and running the tests: a test that still passes does not guard it, and the finding stays open. The mutation sweep makes the commonest of these on its own: it swaps the two sides of a value fallback (`user?.nickname || user?.name`), so a test whose fixture leaves one side empty shows up as a survivor.
  - **Reasoned push-back** (e.g. "this matches the existing pattern, keeping it") = do NOT silently re-post a fresh duplicate comment on a thread they already answered; that reads as ignoring them. Surface their reasoning to the user, and either drop the finding or reply in the existing thread with the counter-point; let the user decide.
  - **No reply / unaddressed** = re-raise, noting it is still open from the prior round.

  Carry the author's responses into Step 4 so the report and any re-drafted comments reflect what was fixed, what was declined-with-reason, and what is genuinely still open. Posting a re-review that ignores the author's replies is a documented trust failure.

- **Uses of what changed:** `bash "${CLAUDE_PLUGIN_ROOT}/scripts/trace-uses.sh" "$DIFF_FILE" > <review-dir>/uses.txt`, from the target repo's root with the head checked out, and `--also <dir>` for a sibling repo the change reaches (an API and the frontend that calls it) when the user names one or its checkout sits beside this one. It lists each function, hook, component, helper, service, field, prop, route or column the diff changes, every use of it across the repo (and the sibling), in files the diff never touches, and the tests that cover those uses. Run those tests when the checkout can run them (unit specs, not an end-to-end suite), and give the correctness topic the list and the results; when it can't, say so in the report. A change's damage usually lands in a file that uses the changed thing, not beside the change, and a topic that searches for those uses finds some; one handed the list judges them all.

- If a script fails, relay its message; fall back to the equivalent `gh`/`git` command by hand only when the script itself is unavailable, and say so in the report.

- **Scope checks (you, before the fan-out).** These are about the target as a whole, so no single topic owns them. Walk each box yourself and record the result as a `SCOPE:` block in the same `BOXES:` shape the reviewers return (Step 3); the verification record audits it (its §V7). A scope finding goes into the report like any topic finding and fails the review the same way.

- [ ] §G1 The target is not stacked: the author's other open PRs were listed (`scope-facts.sh`), and when the diff is large (30+ files) or the PR's base or commits belong to another open branch (compare its head, base and commit count with the listed PRs), the review stops and reports the stacking before any line-level finding, suggesting a rebase onto the default branch. A stacked diff cannot be reviewed in isolation. (N/A: local diff, or the author has no other open PR)
- [ ] §G2 The diff does only what its title and description say. Out-of-scope work (an unrelated refactor, removed public surface, a new abstraction, a bundled feature or option) is one finding asking to split the PR, naming which commits belong in which PR; it is not reviewed silently as if it were in scope. On a re-review the box is checked again against the commits added since the last round: work that arrived between rounds is scoped like a new pull request before any of it is reviewed. (N/A: never; every target has a stated purpose, even if it is only a branch name)
- [ ] §G3 Every linked issue was read in full (the `issue-<n>.md` files `scope-facts.sh` saved, and its `pr-body.md`), and every design, prototype or mockup it links was opened and walked through each state the diff changes (on and off, empty and filled, each role or plan) before any finding about what a person sees. Each constraint the issue states ("no public API change", "must work offline") is checked against the diff, and a violated one is a finding that cites the issue. Each finding about copy, layout, or what shows in which state is checked against the design as well: one the design contradicts is dropped, and one where the issue's text and the design disagree is a question for whoever owns the spec, citing both. For example, faulting a settings page's wording that the linked mockup has word for word, or calling a card's placement wrong when the mockup puts it there. (N/A: no linked issue)
- [ ] §G4 A diff too large to read in one pass (roughly 35KB or more) was read from the saved file in offset/limit chunks, every chunk; no hunk was skimmed. The reviewers get the saved path, not a truncated paste. (N/A: the diff was read whole)
- [ ] §G5 The approach was questioned before the lines. The orchestrator wrote down the result the change is after, then at least one other way to get it, and compared them: fewer mechanisms, fewer places that know the same thing, less code. When another way is materially simpler, it is one design finding that leads the report and any drafted comment, and the line findings it would delete are folded under it instead of listed as separate asks. The orchestrator also grades the diff on the 16 design dimensions listed under the box, one short line of evidence each (a search and its hit count, a file:line, a number, or n/a with a reason): a dimension the diff fails, such as a near-duplicate of something that exists or a value derived where it should be stored, is a finding under the approach. Evidence: the goal in one line, the alternative considered, and why it is or is not simpler. On a re-review it is walked again, and when this round finds a new case of a defect an earlier round fixed in the same code, the recurrence is the evidence: the approach comes back as a finding (a question citing the rounds), even when the author declined it before. (N/A: never; even a one-line change has a goal another shape could meet)
- Design dimensions (§G5): need, existing, ownership, simplicity, scale, correctness, data, compatibility, performance, security, failure, testability, user, convention, cost to keep, scope.
- [ ] §G6 Under the title, `**Does it work / what can it break**` gives before and after numbers (or `not measured: <why>`) and the `Uses:` line; naming and clarity findings end `(non-blocking)` and still fail their topic. Held by `check-review-report.sh`. (N/A: never)
- [ ] §G8 QA walked once, after the review is settled (a clean record for the content), never while a finding or decision is open: a fix after the walk changes what was walked, so it is walked again. On your own change the walk follows a clean self-correct record (`guard-review-walk.sh` refuses the receipt before); on a teammate's PR (no record) it follows the report, and `guard-github-post.sh` holds the post until it passes. Every shape the changed output can take (the data and options it can show, listed in the receipt's `states:` field, two or more per item or `only state: <why>`), every audience (each role; signed out in a fresh profile for each `risk: public or guest path` line), one "after" screenshot per distinct flow. A walk finding is fixed and settled in `final.txt`; a product call goes to the person first. Held by `check-walk-receipt.sh` and `guard-review-walk.sh`. (N/A: `WALK=not-required`)
- [ ] §G9 The PR description reads in under a minute: what changed and why, how to test it, the evidence. It holds no process notes (rounds, topics, receipts), no word counts and no restatement of the diff. (N/A: never)
- [ ] §G11 The skeptic ran before any topic (`kc-reviewer:skeptic`, its block in `<round-dir>/skeptic.txt` passing `skeptic-units.sh check`), then one `kc-reviewer:reviewer` dispatch per topic, all in one message; the session graded none and wrote no rule of its own into the pass, and no verification agent ran. (N/A: never)
- [ ] §G12 Read each changed file whole at the head commit, in offset/limit chunks when long, before grading or trusting a sweep: patterns find only the shapes they name, and the misses a reviewer catches by reading are the ones no sweep lists (a `useMemo` left after its input became stable, a cast to a type that already allows the value, the same chip or badge written twice in one component). The `SCOPE:` block's §G12 line names every file in `changed-files.txt` with its line count (`read whole at the head: src/a.ts (120 lines), src/b.tsx (88 lines)`). Held by `verify-topic-blocks.sh`. (N/A: never)
- [ ] §G10 Screenshots and a walkthrough video are in the PR description, attached as §H9 says. (N/A: the branch changes no file people see rendered)
- [ ] §G13 While topic reviewers ran the repo was locked (`review-lock.sh start`), no edit was made in it (`guard-review-walk.sh` denies one), the lock lifted when `verify-topic-blocks.sh` passed, and a failed block was regraded by its own reviewer on the same diff, not by a new round 1. (N/A: never)
- [ ] §G7 Every finding in `verdicts/*.txt` citing `path:line` is in the report by file basename and line, or on a `Dropped: <file:line> <reason>` line. Held by `check-report-findings.sh`. (N/A: never)

### Step 2: select the topics, run the skeptic, dispatch the reviewer (mandatory: every topic the diff needs, EVERY round)

- First decide which topics this diff needs, by script, never by judgment: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/select-topics.sh" "$DIFF_FILE" "$CHANGED_FILES"`, from the target repo's root. It prints `TOPICS=` (the topics to grade) and one line per topic saying why it runs or why it is N/A, then `WALK=required` or `WALK=not-required` with its reason (see the hard rule on the walk), read from the changed files and the added lines (React only when the diff has `.jsx`/`.tsx` files or a changed module imports React, Rails only for Ruby, rake, Gemfile or `db/` files, and so on).

- On a later round (the delta of your own fixes), run it with `--later-round`: the always-run topics then follow the delta. A delta of test files only runs testing (the code under test did not change, and testing owns whether an assertion is exact); a delta whose every changed line is a rename (`rename-only-lines.sh`) runs naming; any other delta runs the same topics as round 1. Round 1 and a teammate's re-review run it without the flag.

- [ ] Dispatch the `kc-reviewer:reviewer` agent with the Agent tool, once per listed topic, all in one message, after the skeptic (below), and give it `HEAD_SHA`, `DIFF_FILE` and `CHANGED_FILES` from `meta.env`, the repo root and its topics. The reviewer loads each topic's `kc-handbook:<topic>` skill itself, so you paste no rules into the prompt.

- [ ] **Lock the repo while the topic reviewers run, and put the block format in every brief.** Before the dispatch run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-lock.sh" start <round-dir> <repo-root>` (the round folder under `${TMPDIR:-/tmp}/kc-pass-<id>/` or `kc-review-<id>/`): it writes `<round-dir>/review.lock`, and `guard-review-walk.sh` denies every edit inside that repo (the edit tools, a REPL `write(` or `edit(`, a redirect or `tee`, `sed -i`, `rm`, `mv`, `cp` into it, a git command that writes) until the lock lifts. Edits outside the repo, the pass folder and notes included, stay allowed. An edit made while reviewers read the saved diff changes what they grade, so the fix waits for the blocks. The guard reads command text, never what a script writes, so the lock also records the repo's content (`tree-hash.sh`): a round that closes on other content is void, the checker lists the files, and you tell the person how each changed before starting a new round. Feedback that arrives while a round is open is noted, not built, and the caller checks it in its next round. The lock lifts itself when `verify-topic-blocks.sh` passes on the round (every block in, every check clean; `build-review-report.sh` runs it); a reviewer's own `--own-block` check lifts nothing. When the person says a round is hung, `KC_REVIEW_LOCK_SKIP=1 bash "${CLAUDE_PLUGIN_ROOT}/scripts/review-lock.sh" lift <round-dir>`, on their words only. Each brief starts with the block format (the `## Output` section of `agents/reviewer.md`, pasted whole), so a reviewer cannot return a block of another shape. Each reviewer checks its own blocks with `verify-topic-blocks.sh --own-block` before returning (its definition says how); a block that still fails on the session's verification goes back to the same reviewer to be regraded on the same saved diff, never a new round 1: a new round 1 re-reads everything the others settled. (§G13)

| Topic | Dispatch note |
|-------|---------------|
| naming | always |
| clarity | always |
| structure | always |
| simplicity | always |
| datetime | when an added line has date or time code |
| react | when a `.jsx`/`.tsx` file changed or a changed JS/TS module imports React |
| rails | when a Ruby, rake, Gemfile or `db/` file changed |
| i18n | when a locale file changed or an added line calls a translation |
| testing | always; the reviewer returns PASS (N/A) if the diff changes no behavior and touches no test file |
| correctness | always |
| security | when a controller, route, API or route handler, middleware or auth, session, token or webhook file changed, or an added line reads request input or declares a handler |
| project-conventions | when the target repo has `.claude/review-conventions.md` |

- **Verification record.** After the blocks are saved to `verdicts/<topic>.txt`, run `bash "${CLAUDE_PLUGIN_ROOT}/scripts/verify-topic-blocks.sh" [--later-round] <round-dir> <repo-root>` and `bash "${CLAUDE_PLUGIN_ROOT}/scripts/verify-topic-receipts.sh" <round-dir>` (the headline receipt of each trigger group the diff hits): they list one line per mechanical problem (citations that don't resolve at the head, a sweep's hits without a verdict each, a box contradicting its own verdict, a STATUS its boxes contradict, a missing topic or `SCOPE:` block) and you fix those first. The passing output of `verify-topic-blocks.sh` is the verification record, every round: there is no verification agent. What only a reader can judge (cited library claims, defended findings, re-review origins: §V4, §V5, §V6, §V8, §V9, §V10, §V11 in `verification-detail.md`) is for you to check yourself while you verify findings in Step 3.

- [ ] Dispatch exactly the topics `TOPICS=` lists: never leave a listed topic out because it looks inapplicable, and never add or drop one by judgment. A topic the script leaves out is reported ⚪ N/A in the topic table with the script's reason, and `verify-topic-blocks.sh` audits it from that line. A listed topic whose rules turn out not to apply once the reviewer reads the diff still returns `PASS (N/A)` **with the reason**; that verdict is the reviewer's, never an assumption you make on its behalf. When a review covers several diffs at once (a backend and a frontend PR, a stack), each diff gets its own `select-topics.sh` run, and the reviewer can grade every diff that lists a topic, returning one block per diff.

- The `project-conventions` topic is how this skill stays repo-agnostic while still enforcing house rules: the reviewer reads the target repo's own `.claude/review-conventions.md` (if one exists) and grades the diff against whatever that file declares. A repo with no such file is legitimately N/A; it is not this skill's job to invent conventions for a repo that hasn't written any down. When a repo rule contradicts a handbook convention, the repo rule wins for that repo: the reviewer lists the override (its §X3), and you report the handbook box as overridden, citing the repo rule, instead of failing it.

- **Fallback when the reviewer agent is unavailable.** If the Agent call fails because the `kc-reviewer:reviewer` agent type does not exist (for example, the plugin's agents are not registered), dispatch a `general-purpose` agent instead, and tell it to read `${CLAUDE_PLUGIN_ROOT}/agents/reviewer.md` and follow it exactly. If a `kc-handbook:<topic>` skill cannot be loaded, that topic's block is FAIL with the evidence "topic skill unavailable"; never grade a topic from memory. Report every fallback in the output (see Output format).

### The skeptic, before the topics

- The topics grade how each line is written; none asks whether a piece should exist. `kc-reviewer:skeptic` (`${CLAUDE_PLUGIN_ROOT}/agents/skeptic.md`) does, one fresh agent with that one job, dispatched after `select-topics.sh` and before the reviewer. It gets the head SHA, the diff, the changed files and the repo root, and never the author's notes (PR body, commit messages, design files, fix records): they argue for the units it is there to doubt.
- `skeptic-units.sh list` names every unit the diff adds (a file, function, hook, component, constant, type, job, test, config key), every existing type or function that grew and every existing file it touches. Its block answers each with `keep: <reason>` or a finding (`delete`, `reuse`, `move`, `simplify`, `untangle`), and `skeptic-units.sh check` fails one left out. The reuse search and the one-expression-helper rule live there (its §SK2), not in a topic.
- What follows its findings depends on whose change it is. Your own (self-correct): its `delete` and `reuse` findings are fixed first, since a deleted unit needs no grading, and the topics run on what is left. A teammate's PR: the topics run right after it, nothing waits on the author, and each skeptic finding goes in the report under **Skeptic:** and is handled like any topic finding: posted only on the person's word.

### Step 3: what the reviewer is given and returns

- The reviewer's definition (`${CLAUDE_PLUGIN_ROOT}/agents/reviewer.md`) holds how a topic is graded and the block it returns; the dispatch prompt supplies the inputs:

- the head SHA (`HEAD_SHA` from `meta.env`);
- the path to the saved unified diff file (`DIFF_FILE` from `meta.env`);
- the changed-file list (`CHANGED_FILES` from `meta.env`);
- the target repo root;
- the topics to grade, in order.

- **Context you add** (what the author already settled) informs the reviewer; it never narrows what it checks in the diff it was given. On a re-review that diff is the delta, and the reviewer still reads the changed files whole at the head, so new code is judged against the old code it touches. Settled means a design stays, not that it works: the prompt still has the reviewer walk every input that design handles. A brief that called a text-matching swap "accepted; review its correctness" and listed only the round's fix had every topic check that fix, while inputs the design never handled went unchecked for three rounds.

- **Optional inputs**, for a caller that acts on the findings itself (a review on request passes none, and its findings stay one line each). The chat report still shows each finding as one line.
  - `fixes: yes`: the reviewer adds `FIX:` lines and, for mechanical fixes only, `EDIT`/`DELETE`/`MOVE` edits (its definition has the shapes; `check-topic-fixes.sh` lists any edit that breaks them, and the caller reads it as a description). One writer, the caller, writes the code, having read every finding. The reviewer applies no edit.
  - **Mutation output**, for the testing topic (`surviving-mutants.sh`, `kc-handbook:testing`). The caller runs the sweep, not the reviewer: once per area with `--paths` (the unit specs for the server code, a page's end-to-end spec for that page) and the install command as `--setup` when a fresh checkout needs one. It starts the sweep before dispatching the reviewer and dispatches it when the sweep is done. Run inside a dispatch, the sweep's test runs would overlap other dispatches' runs, and a suite that takes a fixed port or a shared build would read another run's server.
  - **Uses**, on every review, for the correctness topic: the `uses.txt` Step 1 saved and the results of the tests it lists. The reviewer gives each listed use one verdict (correctness §B8).

- A block that does not have the shape in the definition, or that has a box with no evidence, is rejected: send it back to the reviewer that wrote it (SendMessage) for the per-box `BOXES:` breakdown, on the same saved diff, before aggregating.

### Step 4: aggregate into one verdict (you, the orchestrator)

- Overall verdict is **PASSED** only when every topic returned `PASS` or `PASS (N/A)`, and the `SCOPE:` block has no FAIL box.
- **A single FAIL box in any one topic means overall FAILED.** State plainly that the review has not passed; do not soften a FAILED into "looks mostly good" or "just nits". A nitpick-severity finding still fails its box and therefore the review; severity calibrates the *comment*, not whether the topic passed.
- **A topic PASSES only when it found nothing. Any finding = that topic FAILED.** Do not let a reviewer (or yourself) return PASS while also listing a finding; that is contradictory and means FAIL. Aggregate by surfacing every finding from every topic; never drop or merge-away a confirmed finding because you judged it intentional/acceptable (that call is the user's; see Hard rules). The report lists all findings found, and the verdict is FAILED if the list is non-empty.
- A built-in box the project-conventions topic lists as overridden (§X3) is reported as overridden, citing the repo rule, and does not fail its topic.
- **Mark what fails safe.** For each finding, ask whether what it describes lets something wrong through: a wrong result or state, data lost or exposed, a crash, a broken use, or a rule broken in code that ships. A finding that doesn't, one that only refuses too much or fails safe (a guard that blocks more than it must, an input nobody sends rejected with an error, an edge case whose worst outcome is a refusal or a no-op), still fails its topic and is reported, with `(fails safe)` at the end of its line. A caller that fixes leaves those unfixed, on the user's open list.
- Save each topic block verbatim to `verdicts/<topic>.txt` beside `review.diff`. `guard-github-post.sh` runs `check-review-report.sh` and `check-report-findings.sh` on a posted verdict report (§G6, §G7), so run them on it first.
- Run `build-review-report.sh [--later-round] <round-dir> <repo-root>`: after `verify-topic-blocks.sh` passes it prints the head line with the verdict, the topic-status table, every finding with the ids of the FAIL boxes that cite its line, and the `Dropped:` lines. Put its output in the report unchanged (see Output format); to change a finding line, change the topic block or `dropped.txt` and run it again.
- On a re-review, run Steps 1-4 on the delta and fold in the author's replies to your prior comments (Step 1): mark each carried-over item as fixed (verify the whole class), declined-with-reason (surface it, don't re-post over their reply), or still-open. Report the new verdict; do not carry forward a prior round's PASS.

- **Self-review trigger:** when *I* am the one implementing changes (not reviewing a teammate's PR), the topic fan-out runs in two cases only: when the user asks for a review, or on the finished change (committed or not) before hand-off, whose fixes are held by tests and reviewed as later rounds. It does not run after each fix, commit or push; the fan-out costs too much time and too many tokens for that. When it runs, lint and types passing is not the same as topic-clean, and every topic's checklist is walked box by box to a PASS. Separately, UI work is looked at rendered in a browser before I call it done (see the verification record's self-review group), since tests lay nothing out; on a task headed for a pull request, that walk is the review's QA step (Step 5, after the review is settled), not a second walk while building.

- **"Matches the existing pattern" is a yellow flag, not a green light.** A reviewer must not pass a box because the diff copied the shape of nearby code. If the surrounding pattern violates the rule, the new code that extends it violates it too. Every copied block, every matched helper, every duplicated key style is evaluated against the rule on its own; nearby precedent is not the evaluation.

### Output format

- [ ] Report directly in chat. No file output. **Be terse.** The reader is the user, not the PR author; they want to scan, not read prose.

- **Rules:**
- One finding = one line. Two short lines max if a fix snippet is genuinely needed.
- **No explanation paragraphs anywhere in the report**: not under a finding, not under the verdict, not as a preamble to a section. The topic table, the finding line and the fix carry the whole message.
- Prefix every finding with a severity color so the user can scan weight at a glance: 🔴 must-fix (real bug, regression, security, drift from a stated convention), 🟠 should-address (correctness gap, validation hole, behavior question that needs an answer), 🟡 low (style, naming, nit, cleanup). These emojis are chat-only: never put them in posted PR comment bodies, where the Conventional Comments label (`issue` / `suggestion` / `nitpick`) carries the weight instead.
- Lead with the file:line. Then the issue. Then the fix (as inline code or short phrase, not a code block, when it fits).
- No code blocks unless the suggested fix is multi-line and cannot be expressed inline.
- Do not repeat the same finding under two topics. Pick the closer fit.
- Skip an empty section's header.

- **Format:**

```
### Review: <PR title>
**Head:** `<short-sha>` · **Verdict:** ✅ PASSED | ❌ FAILED (<n> topic(s) failing)   <- build-review-report.sh; add (re-review: `since <short-sha>`) after the sha

**Does it work / what can it break**
- Measured: <before 420 ms -> after 38 ms>, or `not measured: <why>`.
- Uses: <n> names, <n> uses, <n> break, <n> change; <n> tests run, <n> failed (or why they couldn't run).

**Approach:** <one line: the simpler design and the line findings it replaces, or "no simpler shape found: <the alternative weighed>">.

**Topic status:** (build-review-report.sh, unchanged from here to the Dropped: lines)
| Topic | Status |
|------|--------|
| naming | ✅ PASS / ❌ FAIL / ⚪ N/A |
| clarity | ... |
| structure | ... |
| simplicity | ... |
| datetime | ... |
| react | ... |
| rails | ... |
| i18n | ... |
| testing | ... |
| correctness | ... |
| security | ... |
| project-conventions | ... |
| verification | ... |

**Naming:**
- 🔴 `<file>:L<n>` (§<box ids>): <issue>. <fix as inline code or short phrase>. (non-blocking)
- 🟡 `<file>:L<n>` (§<box ids>): <issue>. <fix>. (non-blocking) (fails safe)

**Clarity:**
- 🟠 `<file>:L<n>` (§<box ids>): <issue>. <fix>. (non-blocking)

Dropped: `<file>:L<n>` (§<box ids>) <finding> Reason: <reason from dropped.txt>.

**i18n:** (paste the per-key audit table from the i18n topic when locale files changed)

**Overridden by repo conventions:** (only when the project-conventions topic listed an override)
- <topic> §<box>: overridden by <repo rule>, `.claude/review-conventions.md:L<n>`.

**Checklist:** (one line per applicable trigger group, per the verification record's "How to use this in the output": a cited receipt, or `n/a, diff does not touch X`)
- Always: <files read at sha, findings cite file:line + sha, nothing posted to GitHub>.
- Scope: <§G1-§G5 and §G12 results, e.g. "not stacked (author has no other open PR); title matches; no linked issue; diff read whole; approach: weighed one grouping step for both cases, the diff's two are needed because <reason>">.
- <trigger group>: <receipt, or "n/a, diff does not touch X">.
- Walk: <`WALK=not-required`, or one line per `walk-item` (the same lines as `walk-receipt.tsv`) with what was seen on that surface; with the public-path reason, also the audiences walked (signed out included) and each replayed write's result>.
- Integrity: <n> fixes re-checked; <n> rewrites checked; <n> findings, <n> verified, <n> dropped, <n> fail safe.

**Fallbacks:** (only when a topic ran as a `general-purpose` agent) <topic>: `kc-reviewer:<topic>` unavailable, ran as general-purpose with `kc-handbook:<topic>`.

**Overall:** <one short sentence; if FAILED, name what must change for the next round to pass>.
```

- The verification record's "How to use this in the output" section, with a full worked Checklist example, is in `${CLAUDE_PLUGIN_ROOT}/skills/code-review/references/verification-detail.md`.

- The **Topic status table is mandatory and follows the §G6 section**: it is the receipt that every topic was checked by its agent this round. A review without the full table (all topics listed, each with PASS / FAIL / N/A) is incomplete. The top-line **Verdict is FAILED if any topic is FAIL**, full stop; do not report PASSED with a failing topic, and do not omit a topic to make the table look clean.

- **Each topic's verdict reflects every box in its checklist, not just the headline rule.** A reviewer reports `PASS` only after walking every box in its topic's `## Review checklist` and citing evidence for each. A vague "naming looks fine" from an agent is a rejected verdict; send it back for the per-box `BOXES:` breakdown. `verify-topic-blocks.sh` holds this (§V13): it lists every box of the topic's checklist (the topic skill's, or the repo's `.claude/review-conventions.md` for project-conventions) that has no verdict, and every box whose evidence is under three words.

- **Examples of good vs bad findings:**

- Bad (too wordy, paragraph-shaped):
> 1. **Opaque local names: `current` / `prev`** (`Widget.tsx:63-66`)
>    In this function, `current` is "the new item" and `prev` is "the previously removed item." A reader has to trace through the logic to figure that out. Suggested: `newItem` / `previouslyRemovedItem`.

- Good (single line, fix in-place):
> - `Widget.tsx:63,66`: `current` / `prev` are opaque. Rename `newItem` / `previouslyRemovedItem`.

- Bad:
> 4. **Magic spread + override + default mix** (`Widget.tsx:72-77`)
>    Three different things happening in one literal: spread, override, default. Reads cleaner as a named helper: ...

- Good:
> - `Widget.tsx:72-77`: Spread + override + default in one literal. Extract a named `revivedItem`.

- If the whole PR looks clean, one line:

```
### Review: <PR title>
**Does it work / what can it break**
- not measured: <why>. Uses: <n> traced, <n> checked.
`<short-sha>` `<file>`: follows existing conventions and naming. No changes.
```

### Drafting and posting PR comments

- This skill does not draft or post PR comments.

### What this skill is not

- It is not a generic style linter substitute and it is not a penetration test: the security topic grades the diff against `kc-handbook:security`, nothing more. Stay focused on the topics above plus any repo-declared conventions.
- It does not post to GitHub on its own.

### Notes for iteration

- This skill is in active iteration. When the user gives feedback ("you missed X", "you flagged a non-issue Y", "we have a convention for Z"):

1. Identify which file the feedback belongs in. **Topic feedback goes to the `kc-handbook` plugin, never to kc-reviewer:**
   - Identifier naming → `plugins/kc-handbook/skills/naming/SKILL.md`
   - Ternaries, comments, magic numbers, other readability smells → `plugins/kc-handbook/skills/clarity/SKILL.md`
   - Code placement, dead wrappers, exports, enums/discriminators → `plugins/kc-handbook/skills/structure/SKILL.md`
   - Reuse / DRY / not-reinventing existing primitives → `plugins/kc-handbook/skills/simplicity/SKILL.md`
   - Dates, times, timezones, locale-dependent formatting → `plugins/kc-handbook/skills/datetime/SKILL.md`
   - React/data-fetching/forms/component-structure conventions → `plugins/kc-handbook/skills/react/SKILL.md`
   - Rails models, layers, queries and N+1s, request risks, backfills, Rails specs → `plugins/kc-handbook/skills/rails/SKILL.md`
   - Translations / locale keys → `plugins/kc-handbook/skills/i18n/SKILL.md`
   - Test coverage, assertions, test setup, test placement → `plugins/kc-handbook/skills/testing/SKILL.md`
   - Who may call a handler, ids that must belong together, replay, scoping, server-owned values, secrets, redirects, injection → `plugins/kc-handbook/skills/security/SKILL.md`
   - Logic bugs, edge cases, data-shape mismatches, regressions of fixed bugs → `plugins/kc-handbook/skills/correctness/SKILL.md`
   - A new deterministic sweep → a script in that topic's `scripts/`, listed under its `## Sweeps`, with a fixture in `plugins/kc-handbook/tests/sweeps/<topic>.sh`
   - Receipts one topic must show for another → `plugins/kc-reviewer/skills/code-review/references/verification-detail.md`
   - How a topic is graded (inputs, procedure, verdict shape) → `plugins/kc-reviewer/agents/reviewer.md`
   - PR scope, stacking, linked issues, reading large diffs → the scope checks in this `SKILL.md` (Step 1)
   - Workflow change, output format change, hard rule → this `SKILL.md`
   - Feedback that is specific to one target repo, not a general rule → suggest the user add it to that repo's own `.claude/review-conventions.md` instead of any file in this kit.

   A topic skill's `## Review checklist` is the one copy of its convention; `plugins/kc-handbook/rules/kc-handbook.md` only points to the skill, so add a new topic there as one pointer line.

2. Update with a concrete pattern, a *why*, and a canonical file path, rather than abstract rules. Concrete examples that future-Claude can grep for beat general principles every time.

3. When adding a new convention, always include at least one canonical file path so future-Claude can verify the convention is real before citing it.

4. **Inline code examples must use generic names AND a generic shape, not specific identifiers OR the specific operation from the case that triggered the update.** Use placeholders like `flagA`, `flagB`, `mode`, `valueByMode`, `someBoolean`, `predicateA`, not identifiers lifted from the current task. Just as important: do not frame the rule around the *operation* that happened to trip it. If a multi-line ternary with a `.filter()` branch triggers the rule, the rule is "multi-line/non-trivial-branch ternaries," NOT "ternaries with `.filter()`"; the branch could be anything. Naming the trigger operation in the rule narrows a general rule to one instance and is exactly how the next instance slips through. State the shape/principle; treat the operation as incidental.

- 4.5. **Express every rule as a checklist of independent failure modes.** When adding or refining a rule, break it into discrete boxes a reviewer can tick one by one. Failing any single box is a finding (see the Hard Rules). A rule written as one prose blob invites "eh, close enough"; a checklist forces a yes/no per failure mode.

- 4b. **Every topic skill with a topic MUST carry a `## Review checklist` block, and every new rule MUST add a box to it.** The reviewers read that block to know what to tick, so a rule that lives only in prose is invisible to its topic. When you add or change a rule, update that skill's `## Review checklist` in the same edit: one box per independent failure mode, each box self-contained enough that an agent can mark it PASS / FAIL / N/A against a diff. A box must state its own N/A condition (e.g. "or N/A: no form schema in diff") so the agent never has to guess whether a silent topic means pass or skip.

5. Keep `SKILL.md` lean. If a section grows beyond a few paragraphs, move it to the agent or topic skill that owns it and replace it with a one-line summary plus pointer.

6. **Hard cap: every `SKILL.md` and agent file stays under 500 lines.** When a topic skill crosses that line, move a cluster of `references/detail.md` into `skills/<topic>/references/<cluster>.md`, linked from the section it replaces by its `${CLAUDE_PLUGIN_ROOT}/skills/<topic>/references/<cluster>.md` path so a topic can read it (examples: `clarity/references/ternaries.md`, `react/references/forms.md`). Keep `## Review checklist` and `## Sweeps` in `SKILL.md`: topics tick only the checklist. Do not let a single file become a kitchen sink.

7. **Splits group by topic, not by physical proximity.** When the 500-line cap forces a split, factor out a *cluster of related rules*, not a single section, and not a grab-bag of whatever happened to be adjacent. A rule that applies broadly to "any unit of code" or "anywhere in the codebase" belongs in the general topic it was already in, not in a narrower one, just because it sat next to that topic's rules in the source.

8. **Do not over-fragment.** Keep small sections inline. A short section does not warrant its own file; splitting would create navigation friction without solving any real organization problem. The signal for a split is *a heavy-reference cluster* (100+ lines or several tightly-related rules), not "every section deserves its own file."

### §G8

- The walk is the default where the change has something to try. Skipping it is the person's call, by typing "skip walk" or "post without walk"; `guard-github-post.sh` records those words in the receipt, and an agent-written skip line is refused.
- Turn the walk on first: `bash "${CLAUDE_PLUGIN_ROOT}/scripts/qa-flag.sh" on --own` for your own change after a clean self-correct record, or `on --report <report>` for a teammate's PR after the report. Only that script moves the flag, and the receipt turns it off.
- A reviewer writes nothing while the review lock holds; it checks its block on stdin and the session saves it.

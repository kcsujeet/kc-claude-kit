# Architecture

How the kit is laid out and why. Every decision cites the Claude Code documentation it rests on, or a measurement taken in this repo when the documentation was silent.

## Layout

```
kc-claude-kit/
├── .claude-plugin/marketplace.json      # plugin entries carry no "version"
├── .github/workflows/ci.yml             # validate, rules lint, script tests, eval records
├── .claude/                             # this repo's hand-off checklist and its end-of-turn hook allowlist
├── scripts/                             # CI checks (lint-rules, check-box-length, check-no-paragraphs, check-retired-words, check-skill-composition, check-always-on, check-version-bumps, check-lesson-proof, ...) and their tests; export-agent-skills.sh copies every skill into another tool's skills directory
├── docs/architecture.md                 # this file
├── CHANGELOG.md
└── plugins/
    ├── kc-dev/                             # one plugin for software development; replaces the main plugins below, which go once nothing depends on them
    │   ├── rules/<page>.md                 # coding rules, a page per kind of file; the frontmatter says which files
    │   ├── skills/<job>/                   # one skill per job, with its own scripts and references beside it
    │   ├── skills/review/scans/<topic>/    # scripts that list lines worth a look; gather.sh runs them all for a review
    │   ├── skills/optimize/references/     # one worked example per kind of slow thing, read only for that kind
    │   ├── agents/                         # reviewer (bugs, rules) and skeptic (should this exist?)
    │   ├── hooks/load-rules.sh             # gives Claude a page when it opens or changes a matching file
    │   ├── hooks/guard-commands.sh         # the only blocks: a merge, a post on someone else's pull request, a private name in a public repo
    │   ├── scripts/default-branch.sh       # the branch a change is compared with; the review and clean-up use it
    │   ├── scripts/pages-for.sh            # which pages a file gets; the hook and the review both ask it
    │   └── tests/
    ├── kc-handbook/                        # standards; depends on nothing
    │   ├── skills/<topic>/SKILL.md         # one topic = one file: Review checklist + Sweeps (used when writing and when reviewing)
    │   ├── skills/<topic>/scripts/*.sh     # that topic's deterministic sweeps
    │   ├── skills/<topic>/references/*.md  # detail.md: examples and edge cases per box; other files hold clusters moved out of it
    │   ├── scripts/added-lines.sh, lib/    # the citation map every topic cites from, and the diff library the sweeps share
    │   ├── tests/                          # sweep and lookup fixtures, their runners, the rule-text tests
    │   └── evals/
    ├── kc-engineer/                        # builds; depends on kc-handbook
    │   ├── skills/                         # staff-frontend-engineer, staff-rails-engineer, assess, shape-the-change, investigate, reproduce-the-issue
    │   ├── hooks/                          # PreToolUse guards: source writes with no shape file, investigation write-ups
    │   ├── scripts/lib/kit-path.sh         # finds kc-handbook
    │   └── tests/
    ├── kc-reviewer/                        # judges a diff; depends on kc-handbook
    │   ├── skills/code-review/             # orchestrator as numbered steps and a checklist; references/ hold the long wording
    │   ├── skills/comment-on-pr/           # drafting and posting comments; on someone else's pull request, only on the user's signal
    │   ├── agents/reviewer.md              # how a reviewer works: loads its topics' checklists, reports problems only
    │   ├── agents/skeptic.md               # runs first: what to delete, reuse, move or untangle
    │   ├── hooks/hooks.json                # the guard on GitHub posts, and the QA guard that holds the verification record
    │   ├── scripts/                        # gather-review, select-topics, trace-uses, orphan-units, wheel-leads, check-review-round, save-review-reports, build-review-report, review-lock, report-locked-change, check-review-report, check-report-findings, check-walk-receipt, skeptic-units, touched-units, unit-surface-growth, review-threads, scope-facts, review-recall, pass-size, build-comment-payloads, check-draft-*, guard-github-post, guard-review-walk, qa-flag, review-tally, unanswered-pr-comments, tree-hash, lib/ (hook-payload, risk-paths, typed-message.jq, kit-path.sh, ...)
    │   ├── tests/
    │   └── evals/                          # one fixture per topic group, run with and without the plugin
    ├── kc-qa/                              # sees it work; depends on kc-handbook
    │   ├── hooks/                          # guard-headed-browser, guard-qa-hosts
    │   ├── skills/                         # test-the-change (ui, ux and e2e checklists), record-video (its recorder in scripts/)
    │   └── evals/
    ├── kc-process/                         # decides who acts when; depends on kc-engineer, kc-reviewer, kc-qa
    │   ├── skills/                         # do-a-task, self-correct, ready-for-human-review, look-back, clean-up, delegate, init
    │   ├── rules/                          # hand-written, installed by install-rules.sh
    │   │   └── kc-process.md               # pointer rule: "doing X -> load skill Y", scoped by paths to code and manifests
    │   ├── hooks/hooks.json                # session-start line; first-prompt rules install; guards for hand-offs, merges, prose rules, lessons and unchecked claims; look-back and reload reminders; per-turn reply rules
    │   ├── scripts/                        # self-correct-record, ready-receipt, change-class, approvals-needed, feedback-ledger, feedback-queue, ship, branch-skip, task-claims, the guard-* and remind-* scripts, install-rules, update-marketplace, check-loaded-version, cost scripts, lib/ (hook-input, reply-misses, kit-path.sh)
    │   └── tests/
    ├── kc-autopilot/
    │   ├── skills/                         # kc-init (writes and proves .claude/autopilot.json), kc-run (the staff engineer: validate, decide, contract, start the workflow, report)
    │   ├── workflows/deliver.js            # per-unit pipeline: engineer, review, QA, ship
    │   ├── agents/<role>.md                # engineer, staff-reviewer, review-prep, lens-reviewer, skeptic, triage, qa-persona, verifier, ops, shipper
    │   ├── hooks/hooks.json                # PreToolUse guard for kc-autopilot:* agents
    │   ├── scripts/*.sh                    # guard, read-config, validate-plan, worktree, boot-app, run-checks, qa-browser, ...
    │   └── tests/                          # script runners, workflow syntax and simulation; e2e/ is manual and costs money
    ├── kc-instructions/                    # kc-audit skill; the claude- prefix is reserved
    └── kc-status-bar/                      # mod
```

## Names (the contract every part follows)

- `kc-dev` has a skill per job, named after it, and stands alone. What follows about topics, boxes and layers describes the older plugins (`kc-handbook`, `kc-engineer`, `kc-reviewer`, `kc-qa`, `kc-process`), which stay until nothing depends on them.
- Skills are written `plugin:skill`, with no `kc-` prefix on the skill: `kc-dev:review`, `kc-handbook:naming`, `kc-engineer:assess`, `kc-reviewer:code-review`, `kc-qa:test-the-change`, `kc-process:do-a-task`.
- Links point one way: process -> roles (engineer, reviewer, qa) -> handbook. A plugin's skills and agents name only plugins below it; a role never names another role. A script two plugins use lives in the lower plugin and the higher one finds it through `scripts/lib/kit-path.sh`, which each plugin that needs it carries (`scripts/tests/kit-path.test.sh` holds the copies equal). `scripts/check-skill-composition.sh` (CI) enforces the direction and fails a cycle.
- The kit has one word for what a review grades: a topic (`TOPICS=` from `select-topics.sh`). `scripts/check-retired-words.sh` (CI) fails the retired word in any tracked file or file name.
- Handbook topics, each a skill at `plugins/kc-handbook/skills/<topic>/SKILL.md`:

| Topic | Graded by the reviewer |
|---|---|
| naming, clarity, structure, simplicity | yes |
| datetime, react, rails, i18n | yes, when the diff has its trigger (`select-topics.sh`) |
| testing, correctness, security | yes |
| performance | yes, inside the correctness block (its §PF boxes) |
| type-safety, error-handling, dependencies | no (rules only); the autopilot lens reviewers use them |

- One more topic has no handbook skill: `project-conventions`, graded from the target repo's `.claude/review-conventions.md`.
- One review per change: `kc-reviewer:skeptic` first, then three `kc-reviewer:reviewer` dispatches at once, two for bugs and one for the rules. Each reports problems only; `check-review-round.sh` closes the round. Later edits get no review unless `next-review.sh` finds a new risk or over 200 new lines.

- Autopilot agents, at `plugins/kc-autopilot/agents/<role>.md`, dispatched by `workflows/deliver.js` as `agentType: 'kc-autopilot:<role>'`:

| Agent | Model | Does |
|---|---|---|
| `kc-autopilot:engineer` | `inherit` | Proposes approaches, then builds the chosen one, tests first, in the unit's worktree |
| `kc-autopilot:staff-reviewer` | `best` | Picks the approach before any code; judges the final diff before a PR opens |
| `kc-autopilot:review-prep` | `inherit` | Runs `kc-reviewer`'s gather step and writes the SCOPE block; returns them verbatim |
| `kc-autopilot:lens-reviewer` | `inherit` | Reviews the diff through one lens (security, data, compatibility, and so on) |
| `kc-autopilot:skeptic` | `inherit` | Read-only: tries to refute one serious lens finding; two run per finding |
| `kc-autopilot:triage` | `inherit` | Sorts findings into fix or dismiss, with reasons |
| `kc-autopilot:qa-persona` | `inherit` | Drives the running app in a headless browser as one persona and reports bugs |
| `kc-autopilot:verifier` | `inherit` | Reproduces QA bugs and checks every criterion itself; never the author of the code |
| `kc-autopilot:ops` | `inherit` | Runs a bundled script and returns its output verbatim |
| `kc-autopilot:shipper` | `inherit` | Pushes the branch, opens the ready PR, stacks it, waits for CI |

- A topic skill's body has these sections, in this order:

1. `## Review checklist`: the `- [ ] §<id> ... (N/A: ...)` boxes, ticked when writing and by the reviewer when reviewing, then one line pointing to `references/detail.md` (examples and edge cases per box; the detail of each box that applies is read before acting, and a file under ~200 lines is read whole). When that file nears 500 lines, a cluster moves to `references/<cluster>.md`, linked by its `${CLAUDE_PLUGIN_ROOT}` path; topics read it from there. Topics with no checklist (dependencies, error-handling, type-safety) keep their `## Rules` as the body.

- A process or review skill (`kc-engineer:assess`, `kc-process:look-back`, `kc-reviewer:code-review`, `kc-process:self-correct`, `kc-process:ready-for-human-review`, `kc-qa:test-the-change`, and the like) is numbered steps, each one action or script call, ending in a checklist of boxes to tick. Its long wording and examples live in `references/detail.md` under `### Step N` or `### §<id>`, the section of each step that applies read before acting (a file under ~200 lines read whole); target at most 2,000 words in the `SKILL.md`.
2. `## Sweeps`: the bundled scripts, each run as `bash "${CLAUDE_PLUGIN_ROOT}/skills/<topic>/scripts/<name>.sh" <diff-file>`, printing one `file:line: text` hit per line and nothing else. A lookup, which takes a name or a key instead of a diff (`naming/scripts/name-collisions.sh`, `i18n/scripts/locale-duplicates.sh`), is listed there too and says so. kc-engineer's two sweeps run through kc-handbook's runner (`run-sweeps.sh plugins/kc-engineer`). A sweep is built for recall, not precision: it lists every candidate of its class, loose matches included, and the topic gives each hit a verdict (a finding, or dismissed with its reason). A shape left out to keep a sweep quiet never reaches the reviewer; a hit the reviewer dismisses costs one line.

- Posting approval token: a GitHub write passes the kc-reviewer guard only when the same Bash command contains `KC_REVIEW_POST_APPROVED=1`, typed after the user's explicit post signal. A comment or reply on the signed-in user's own pull request needs none.

- Each checklist box (under `## Review checklist`, `## Checklist`, `## Investigation checklist` or `## Approach checklist`) is one line of at most 220 characters (`scripts/check-box-length.sh`, CI); longer wording lives in the skill's `references/detail.md` under `### §<id>`.

- Typed-phrase approvals (`approve merge`, `approve the new rule`): the guard passes only when the command carries its `KC_*=1` token and a message the user typed since the branch's first commit over the default branch holds the phrase (`user_approved` in kc-process's `lib/hook-input.sh`); on the default branch only the latest typed message counts. A phrase typed before the branch existed never counts. `guard-unchecked-claim.sh` counts the staged diff as read for a commit message, and text inside a commit's `-m` is not read as a command by the publish guards (`without_commit_message` in `lib/hook-input.sh`).

## Decisions

- A guard judges what a command does, not the words in it: `walk_segments` (kc-process's `lib/hook-input.sh`) empties text a command only prints or searches for, unless a shell then runs it, and `guard-batched-wait.sh` reads only the commands a script starts (`guard-mentions.test.sh`).
- Only the person's own typing approves: `typed-message.jq` leaves out what another session relayed, and a worker session reads the approval from the person's transcript (`CLAUDE_PERSON_TRANSCRIPT`, `person-words.test.sh`). Every phrase asked for is plain words (`approval-phrases.test.sh`).
- Guards read command text, never what a script a command starts writes, so each has a content backstop: the review lock records the repo's tree (`tree-hash.sh`) and `check-review-round.sh` refuses a round that closes on other content; kc-engineer's `guard-shape.sh` runs as a Stop hook and reports a change on a branch with no approved plan once per content; `guard-hand-off.sh` refuses its first push. `tree-changes.sh` lists the files and leaves out the commit step's own version bump. A guard's refusal ends "Don't work around this. Any other route is caught."
- The QA flag: `qa-flag.sh` (kc-reviewer) is the only thing that moves it, on a clean self-correct record, a finished review report or the person's typed "allow QA", and off when the QA run's receipt is written or on "stop QA". `guard-review-walk.sh` refuses a receipt while it is off and any other write to its folder (`~/.claude/kc-qa`). kc-qa's `guard-qa-hosts.sh` reads it and refuses a browser tool call on a host in `~/.claude/kc-qa-hosts.txt`, or one with no URL after such a host, while it is off (an app on this machine is never held). `process-plan.sh tests` holds a second test of the same content to the plan's count ("approve extra QA").

### One file per convention, used when writing and when reviewing

- Before this layout, every convention was stated twice, once as a rule and once as a review reference, and the two drifted (barrels, `null` inside a map, `if` nesting disagreed). Each topic is now one skill holding both halves.

- The reviewer loads each topic with the Skill tool, since one agent grades many topics and a subagent's `skills:` field is static frontmatter that cannot take the topic as a parameter ([subagents](https://code.claude.com/docs/en/sub-agents)). `${CLAUDE_PLUGIN_ROOT}` inside a loaded skill expands to the owning plugin's directory, which is how the reviewer finds the sweep scripts of kc-handbook.

### Coding rules load from a hook, not from a skill (kc-dev)

- A rule helps only when it is read before the code is written. In 28 days of sessions the topic skills of `kc-handbook` were loaded 1,595 times by reviewers and 74 times by main sessions, so most rules arrived at the review.
- `kc-dev` keeps rules as pages, and a PostToolUse hook adds the matching pages to Claude's context when it opens or changes a file. Measured on 2.1.356: the text of a skill with `paths:` was not in context after reading a matching file (0 of 2 runs); text added by a plugin's hook was (2 of 2).
- Until the old plugins are removed, a page and its `kc-handbook` topic say some of the same things. New rules go into the pages only.
- Nothing is copied to the user's machine and nothing loads at session start. Each page is given once per session and agent, and again after a compaction. One call's text stays under the 10,000 characters Claude Code passes on ([hooks](https://code.claude.com/docs/en/hooks)); `load-rules.test.sh` holds that and the size of the page every code file gets.

### A pointer rule stays, because `paths:` skills do not auto-load

- Skills accept `paths:` ([skills](https://code.claude.com/docs/en/skills)), which suggested the rule copies could go. Measured on 2.1.280: after reading a matching file, a `paths:`-scoped plugin skill's content was not in context; it loads only when the model invokes it. Rules load when a matching file is read ([memory](https://code.claude.com/docs/en/memory)), and plugins cannot ship rules, so `/kc-process:init` still copies them into `.claude/rules/`.

- In the plugins `kc-dev` will replace, the rules shrank to one pointer file, `rules/kc-process.md` ("doing X -> load skill Y"), so the conventions have one copy, in the skills. Earlier versions generated a copy of each skill's rules into `rules/kc-<topic>.md`; `install-rules.sh` removes those stale copies. `init` writes a version stamp that the plugin's hook compares with the installed plugin on a session's first prompt, so stale copies are reported instead of silently kept. The hook also installs the home copy (`~/.claude/rules`) when none exists and refreshes it when stale, since the kit does not work without the copy and asking is a step nobody needs to decide; it never writes a project's files, and `KC_PROCESS_AUTO_INSTALL=0` turns it back to report-only.

### One reviewer agent grades every topic

- Plugins ship subagents from `agents/`, named `plugin:agent` ([plugins](https://code.claude.com/docs/en/plugins)). The documented practices are single responsibility, restricted tools, and a model matched to the task ([subagents](https://code.claude.com/docs/en/sub-agents)). The reviewer is read-only (`Read, Grep, Glob, Bash`, plus `Skill` to load each topic) and has one job: grade the topics it is given, one at a time, so no box of one topic is crowded out by another. Twelve per-topic agents, a template and a build script used to say the same contract twelve times; one agent prompt is the only place that says how a topic is graded.

### Deterministic checks are scripts

- "Prefer scripts for deterministic operations", and for a script that is executed "only the script's output consumes tokens" ([skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices)). Sweeps are scripts with fixture tests, so a broken regex fails CI instead of passing a review. The same goes for line numbers: `kc-handbook`'s `scripts/added-lines.sh` prints every added line with its source line number, and topics cite from it. Measured before it existed, topics read positions out of the saved diff file and cited lines that did not exist in the source.

- Orchestration steps are scripts too, tested against a stub `gh`: `kc-process:init` runs `kc-process`'s `scripts/install-rules.sh`, `kc-reviewer:code-review` gathers its diff, scope facts and reply threads with `kc-reviewer/scripts/`, and `kc-reviewer:comment-on-pr` validates comment anchors and builds payloads with `build-comment-payloads.sh`.

### Checks sit on the action, never at the end of the turn

- A Stop or SubagentStop hook runs after the person has read the reply, so a reminder or block there only adds "Stop hook reported a problem" and a box-ticking line, and never improves the work. Put a check where it can still change what Claude does: a PreToolUse hook that denies the action it prevents, or UserPromptSubmit or PostToolUse `additionalContext` that reaches Claude before its next action (invisible to the person). An end-of-turn hook stays only for work that has to happen at the end of a turn and neither reminds nor blocks (recording state silently for the next turn). `scripts/check-stop-hooks.sh` holds it in CI: every Stop or SubagentStop hook must be in `.claude/stop-hooks-allowed.txt` with that reason, and a listed script that blocks or reminds fails. `kc-reviewer` once had five blocking Stop hooks; three moved to the action and two record silently.

### Posting is user-invoked and enforced

- Posting is task content, the kind a skill's `disable-model-invocation: true` could keep to user invocation ([skills](https://code.claude.com/docs/en/skills)), but `kc-reviewer:comment-on-pr` carries no such flag: Claude loads it before drafting any comment, and what stops a post is the `guard-github-post.sh` hook. Instructions are "context, not enforced configuration"; a PreToolUse hook is what blocks an action ([memory](https://code.claude.com/docs/en/memory), [hooks](https://code.claude.com/docs/en/hooks)).

### kc-autopilot: orchestration is a workflow, judgment is the staff model

- Measured on Claude Code 2.1.292 unless stated.

- **Orchestration is a workflow script.** A unit's loop (engineer, review, triage, QA, verify, fix, ship) is a fixed sequence with fan-out and a bounded number of rounds, which is what a workflow script is for: plain JavaScript that dispatches agents and returns a result, with no model deciding the control flow ([workflows](https://code.claude.com/docs/en/workflows)). The script keeps to the documented rules: a pure-literal `meta` first and no clocks, randomness or `import()`, so a run is resumable. A skill starts it by name: a skill that called the Workflow tool with `spike:s1` started a plugin workflow, and the commit landed only in the worktree it was given (spike S3). Approval-prompt behaviour could not be observed headlessly, so the README tells users to pre-allow `Workflow(kc-autopilot:deliver)` or use auto mode ([permission modes](https://code.claude.com/docs/en/permission-modes)).

- **Judgment is the staff model, and only there.** The decisions a junior cannot be trusted with, the cross-unit approach, each unit's contract and personas, picking among the engineer's approaches and the final proportionality topic, belong to the `run` skill and `kc-autopilot:staff-reviewer`, on `best`. Everything else runs on the strongest model too (`workers` defaults to `best`; the kit uses no mid-tier model). Both come from `.claude/autopilot.json` `models` ([model config](https://code.claude.com/docs/en/model-config)), and the skill's own `model: best` applies to that skill's turn only, so the README suggests `/model best` for users who want the main session on it throughout.

- **Workers are plugin agents.** A workflow resolves a plugin agent by `agentType`; the hook input for such an agent carries `agent_type` as `<plugin>:<name>`, here `kc-autopilot:engineer` (spike S1, [subagents](https://code.claude.com/docs/en/sub-agents)). A worktree is chosen by the absolute path in the agent's prompt: both the agents' and the hooks' `cwd` stay at the launch repo, not the worktree (spike S1, confirmed in the e2e run). So `guard.sh` decides on `tool_input` paths and never on `cwd`.

- **Workflow agents cannot spawn agents.** Measured in the e2e run: an agent dispatched from a workflow has no `Agent` tool. So `deliver.js` runs `kc-reviewer:code-review`'s steps itself: the gather script, one dispatch per reviewer and `check-review-round.sh` through the ops agent (found through `scripts/plugin-root.sh`).

- **QA is a real browser, driven by Bash.** Three parallel runs of a pinned Playwright 1.64.0 script, started within 7 ms of each other, each produced its screenshot with no profile-lock errors, because `launch()` uses a temporary profile per browser (spike S2). So each persona drives its own headless browser against its unit's own app instance, whose port comes from `launch.ports` and whose data must be isolated per unit by the recipe, otherwise `init` sets `max_parallel_units` to 1.

- **The guard is a hook, and a guardrail rather than a sandbox.** Instructions are context; a `PreToolUse` hook is what blocks ([hooks](https://code.claude.com/docs/en/hooks)). `scripts/guard.sh` acts only when `agent_type` starts with `kc-autopilot:`, so it never touches the user's own session or other plugins' agents, and it fails closed for those agents (missing `jq`, unparseable input, a decision slower than its deadline, since a timed-out hook is non-blocking). It reads Bash the way bash does for the cases that matter, joined continuations and allowlisted heredoc bodies, and denies merges and auto-merge, force-pushes and pushes to `main`, edits to run files and the config, skipped or deleted tests, and, for the engineer, risky paths and new dependencies. It cannot see what a script an agent writes and then runs will do. The backstop is the staff reviewer's final check on every diff and the fact that the user merges.

- **Stacks use GitHub's native API, with a fallback.** Units that depend on each other are linked as stacked pull requests through the REST API ([stacks](https://docs.github.com/en/rest/pulls/stacks)), pinned to an API version, not through a `gh` subcommand whose behaviour varies with the installed version. Any failure leaves a plain base-branch chain and says so in the report; nothing is merged to make a stack linear.

- **Cost is real and measured, not estimated.** A 2-unit dry run on the fixture in `plugins/kc-autopilot/tests/e2e/` cost about $6 to $8 and 8 to 12 minutes, with roughly 75 to 110 agents. That path is manual, not in CI, for the reason evals are on demand: it spends model calls.

### Files a repo can add

- All optional. `kc-dev` reads only the hand-off checklist; the older plugins read all four.

| File | What it does |
|---|---|
| `.claude/hand-off-checklist.md` | Lists what a pull request must have before review |
| `.claude/review-conventions.md` | Adds the repo's own review rules, which win over the built-in ones |
| `.claude/sensitive-paths.txt` | Marks extra paths as risky |
| `.claude/public-paths.txt` | Marks pages a signed-out visitor reaches, so reviews check them signed out |

### Which model does what

- Everything runs on Opus. Agents inherit the main session's model, and reviewer agents run at medium effort. See [`kc-process:delegate`](../plugins/kc-process/skills/delegate/SKILL.md).
- We used to give the smaller work to Sonnet, but the results were not good enough, so it now all runs on Opus.

```mermaid
flowchart TD
  M["Main session<br/>Opus · high<br/>plans and routes work"]
  T["Task and review sessions<br/>Opus · medium<br/>assess, judge, decide"]
  X["Mechanical sessions<br/>Opus · medium<br/>exact steps, e.g. cleanup"]
  H["Hands-on agents<br/>Opus (inherited)<br/>code, tests, QA"]
  G["Reviewer agents<br/>Opus (inherited) · medium<br/>two for bugs, one for rules"]
  U["Unnamed agents<br/>Opus (default)<br/>no model named"]
  M --> T
  M --> X
  T --> H
  T --> G
  T --> U
  classDef decide fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
  class M,T,U,X,H,G decide
```

### Versioning

- `version` lives in each `plugin.json` only; setting it in the marketplace entry too is masked by `plugin.json` without warning ([marketplaces](https://code.claude.com/docs/en/plugin-marketplaces)). Each plugin declares the plugins it uses in `dependencies` with a semver range (kc-engineer and kc-reviewer: kc-handbook; kc-process: kc-engineer, kc-reviewer, kc-qa; kc-autopilot: kc-process, kc-reviewer, kc-handbook, kc-qa), and `scripts/check-dependency-ranges.sh` holds the ranges to the versions in the repo. Releases are tagged `{plugin}--v{version}` with `claude plugin tag`, which dependency resolution reads ([plugin dependencies](https://code.claude.com/docs/en/plugin-dependencies)).

### Tests

- `claude plugin validate --strict` and the script tests run on every PR. `claude plugin eval` suites live in each plugin's `evals/` and run each case with and without the plugin ([plugin evals](https://code.claude.com/docs/en/plugin-evals)); they cost model calls, so they run locally on your own login, and CI runs no model: it checks the `proof.json` each changed case commits (`scripts/run-changed-evals.sh`).

- How well the reviewer finds known defects is measured the same way: `kc-reviewer/scripts/review-recall.sh` scores a local review run against the generic cases in `plugins/kc-reviewer/tests/recall/cases/` and commits the score; the `recall-record` CI job re-reads it with no model and no key, and fails changed cases, a hand-edited score or a lower recall than the base. The shape-the-change dimensions are one list in three places (`check-shape.sh`, the skill, the reviewer's approach box) that `scripts/check-shape-dimensions.sh` keeps equal.

### Other agents

- Skills follow the Agent Skills standard ([skills](https://code.claude.com/docs/en/skills)). Gemini CLI reads workspace and extension skills, and an extension is a `gemini-extension.json` with `skills/` beside it ([Gemini extensions](https://geminicli.com/docs/extensions/reference/)); Antigravity reads `.agents/skills/` and plugin skills under `~/.gemini/antigravity-cli/plugins/<name>/skills/` ([Antigravity](https://antigravity.google/docs/skills)). `scripts/export-agent-skills.sh` copies the kit's skills into any of those. The reviewer agent and the hooks are Claude Code features and do not carry over; other tools run the topics inline from the skills, and kc-engineer's sweeps need kc-handbook beside them.

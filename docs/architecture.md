# Architecture

How the kit is laid out and why. Every decision cites the Claude Code documentation it rests on, or a measurement taken in this repo when the documentation was silent.

## Layout

```
kc-claude-kit/
├── .claude-plugin/marketplace.json      # plugin entries carry no "version"
├── .github/workflows/ci.yml             # validate, rules lint, script tests, eval records
├── .claude/                             # this repo's hand-off checklist and its end-of-turn hook allowlist
├── scripts/                             # CI checks (lint-rules, check-box-length, check-no-paragraphs, check-always-on, build-topic-agents, check-version-bumps, check-lesson-proof, ...) and their tests; export-agent-skills.sh copies every skill into another tool's skills directory
├── docs/architecture.md                 # this file
├── CHANGELOG.md
└── plugins/
    ├── kc-conventions/
    │   ├── .claude-plugin/plugin.json      # version lives here only
    │   ├── skills/
    │   │   ├── kc-<topic>/SKILL.md         # one topic = one file: Review checklist + Sweeps (the checklist is used when writing and when reviewing)
    │   │   ├── kc-<process>/SKILL.md       # a process skill (assess, shape-the-change, look-back, ...): numbered steps, then a Checklist
    │   │   ├── kc-<topic>/scripts/*.sh     # that topic's deterministic sweeps
    │   │   ├── kc-<topic>/references/*.md  # detail.md: examples and edge cases per box; other files hold clusters moved out of it
    │   │   ├── do-a-task/SKILL.md       # the order of work, and the skill that holds each step
    │   │   └── init/SKILL.md            # copies the rules into a project (on request)
    │   ├── rules/                          # hand-written, installed by install-rules.sh
    │   │   ├── kc-conventions.md           # pointer rule: "doing X -> load skill Y", scoped by paths to code and manifests
    │   │   └── kc-always.md                # always loaded: reply rules and pointers to kc-process:do-a-task, kc-engineer:check-claims, kc-process:delegate, kc-process:look-back
    │   ├── scripts/install-rules.sh        # what kc-process:init and the first-prompt hook run: copies rules/, removes stale generated kc-*.md copies, writes the version stamp
    │   ├── tests/                          # sweep and lookup fixtures, their runners, install-rules and mutation-sweep tests
    │   ├── hooks/                          # first prompt: installs or refreshes ~/.claude/rules and reports a stale project copy; PreToolUse guards for source reads through the shell, forks of a large context, investigation write-ups and source writes with no shape file
    │   └── evals/
    ├── kc-reviewer/
    │   ├── .claude-plugin/plugin.json      # depends on kc-conventions
    │   ├── skills/
    │   │   ├── kc-reviewer:code-review/             # orchestrator as numbered steps and a checklist; references/ hold the long wording
    │   │   ├── kc-reviewer:post-review/             # drafting and posting comments, posted only on the user's signal
    │   │   ├── kc-process:self-correct/            # review and QA of your own change, fixed in rounds until clean; its record is keyed on the content's tree hash
    │   │   └── kc-process:ready-for-human-review/  # is this change ready for a human reviewer: record match, hand-off grade, receipt
    │   ├── agents/<topic>-topic.md          # one reviewer per topic (generated from ../topic-agent.template.md by scripts/build-topic-agents.sh), plus project-conventions-topic.md and verification-topic.md (the judgment half; scripts count the rest)
    │   ├── hooks/hooks.json                # session-start hand-off reminder; plugin updates and the loaded-version check; guards for GitHub posts, hand-offs, merges, loop stops and unchecked claims; look-back reminders; per-turn reply rules naming the last reply's misses
    │   ├── scripts/tree-hash.sh, self-correct-record.sh, review-mode.sh (the one reader of `KC_REVIEW_MODE`: parallel or sequential topics), branch-skip.sh (a skip recorded once per branch), gather-review.sh (--worktree), guard-github-post.sh, guard-hand-off.sh, guard-loop-stop.sh, guard-prose-rule.sh, guard-batched-wait.sh, guard-merge.sh, remind-look-back.sh, remind-look-back-prompt.sh, remind-after-replies.sh, check-reply-sources.sh, check-reply-length.sh, remind-reply-rules.sh, update-after-merge.sh, lib/hook-input.sh, lib/reply-misses.sh, lib/typed-message.jq
    │   ├── scripts/change-class.sh, approvals-needed.sh  # a small change's lighter path through the guards; every typed phrase ahead in one block
    │   ├── scripts/guard-ask-product-only.sh  # denies a question to the person that holds code or review words or does not say its product, scope, irreversible or intent kind
    │   ├── scripts/guard-review-walk.sh, lib/review-dir.sh  # no verification record dispatch while the walk receipt kc-reviewer:code-review writes fails (PreToolUse)
    │   ├── scripts/guard-unchecked-claim.sh     # PreToolUse: denies a commit message, PR or issue text or tracker write that states a fact about code, data or a tool that nothing in the turn read
    │   ├── scripts/update-marketplace.sh, check-loaded-version.sh  # plugin updates during a session; the one check of the loaded version, for the whole kit
    │   ├── scripts/verify-topic-blocks.sh, verify-topic-receipts.sh  # the mechanical half of the verification record: citations, per-hit verdicts, STATUS, SCOPE, and each trigger group's headline receipt
    │   ├── scripts/*.sh                    # gather-review, scope-facts, review-threads, build-comment-payloads, check-draft-names
    │   ├── tests/
    │   └── evals/
    ├── kc-autopilot/
    │   ├── .claude-plugin/plugin.json      # depends on kc-reviewer, kc-conventions, kc-verify
    │   ├── skills/
    │   │   ├── init/SKILL.md            # user-invoked: writes and proves .claude/autopilot.json
    │   │   └── kc-run/                     # the staff engineer: validate, decide, contract, start the workflow, report
    │   ├── workflows/deliver.js            # per-unit pipeline: engineer, review, QA, verify, ship
    │   ├── agents/<role>.md                # engineer, staff-reviewer, review-prep, lens-reviewer, skeptic, triage, qa-persona, verifier, ops, shipper
    │   ├── hooks/hooks.json                # PreToolUse guard for kc-autopilot:* agents
    │   ├── scripts/*.sh                    # guard, read-config, validate-plan, worktree, boot-app, run-checks, qa-browser, pr-body, ...
    │   └── tests/                          # script runners, workflow syntax and simulation; e2e/ is manual and costs money
    ├── kc-verify/                          # kc-qa:ui, kc-qa:ux and kc-qa:e2e skills
    ├── kc-instructions/                    # kc-audit skill; the claude- prefix is reserved
    ├── kc-usage-band/                      # mod
    └── kc-image-preview/                   # mod
```

## Names (the contract every part follows)

- Convention topics, each a skill at `plugins/kc-conventions/skills/<topic>/SKILL.md`, invoked as `kc-conventions:kc-<topic>`:

| Topic | Has a review topic | Topic agent |
|---|---|---|
| naming | yes | `kc-reviewer:naming-topic` |
| clarity | yes | `kc-reviewer:clarity-topic` |
| structure | yes | `kc-reviewer:structure-topic` |
| simplicity | yes | `kc-reviewer:simplicity-topic` |
| datetime | yes | `kc-reviewer:datetime-topic` |
| react | yes | `kc-reviewer:react-topic` |
| i18n | yes | `kc-reviewer:i18n-topic` |
| testing | yes | `kc-reviewer:testing-topic` |
| correctness | yes | `kc-reviewer:correctness-topic` |
| security | yes | `kc-reviewer:security-topic` |
| type-safety | no (rules only) | |
| error-handling | no (rules only) | |
| rails | yes | `kc-reviewer:rails-topic` |
| performance | yes, graded inside the correctness topic (its §PF boxes) | `kc-reviewer:correctness-topic` |
| dependencies | no (rules only) | |

- Two reviewers own no topic skill: `kc-reviewer:project-conventions-topic` (reads the target repo's `.claude/review-conventions.md`) and `kc-reviewer:verification-topic` (judges what scripts cannot: cited library claims, defended findings, renamed-is-not-fixed, walk receipts; `verify-topic-blocks.sh` and `verify-topic-receipts.sh` run first and count the rest; dispatched second).

- Autopilot agents, at `plugins/kc-autopilot/agents/<role>.md`, dispatched by `workflows/deliver.js` as `agentType: 'kc-autopilot:<role>'`:

| Agent | Model | Does |
|---|---|---|
| `kc-autopilot:engineer` | `sonnet` | Proposes approaches, then builds the chosen one, tests first, in the unit's worktree |
| `kc-autopilot:staff-reviewer` | `best` | Picks the approach before any code; judges the final diff before a PR opens |
| `kc-autopilot:review-prep` | `sonnet` | Runs `kc-reviewer`'s gather step and writes the SCOPE block; returns them verbatim |
| `kc-autopilot:lens-reviewer` | `sonnet` | Reviews the diff through one lens (security, data, compatibility, and so on) |
| `kc-autopilot:skeptic` | `sonnet` | Read-only: tries to refute one serious lens finding; two run per finding |
| `kc-autopilot:triage` | `sonnet` | Sorts findings into fix or dismiss, with reasons |
| `kc-autopilot:qa-persona` | `sonnet` | Drives the running app in a headless browser as one persona and reports bugs |
| `kc-autopilot:verifier` | `sonnet` | Reproduces QA bugs and checks every criterion itself; never the author of the code |
| `kc-autopilot:ops` | `sonnet` | Runs a bundled script and returns its output verbatim |
| `kc-autopilot:shipper` | `sonnet` | Pushes the branch, opens the ready PR, stacks it, waits for CI |

- A topic skill's body has these sections, in this order:

1. `## Review checklist`: the `- [ ] §<id> ... (N/A: ...)` boxes, ticked when writing and by a reviewer when reviewing, then one line pointing to `references/detail.md` (examples and edge cases per box, read when a box is unclear). When that file nears 500 lines, a cluster moves to `references/<cluster>.md`, linked by its `${CLAUDE_PLUGIN_ROOT}` path; topics read it from there. Topics with no checklist (dependencies, error-handling, type-safety) keep their `## Rules` as the body.

- A process or review skill (`kc-engineer:assess`, `kc-process:look-back`, `kc-reviewer:code-review`, `kc-process:self-correct`, `kc-process:ready-for-human-review`, `kc-qa:ui`, and the like) is numbered steps, each one action or script call, ending in a checklist of boxes to tick. Its long wording and examples live in `references/detail.md` under `### Step N` or `### §<id>`, read when a step is unclear; target at most 2,000 words in the `SKILL.md`.
2. `## Sweeps`: the bundled scripts, each run as `bash "${CLAUDE_PLUGIN_ROOT}/skills/<topic>/scripts/<name>.sh" <diff-file>`, printing one `file:line: text` hit per line and nothing else. A lookup, which takes a name or a key instead of a diff (`naming/scripts/name-collisions.sh`, `i18n/scripts/locale-duplicates.sh`), is listed there too and says so.

- Posting approval token: a GitHub write passes the kc-reviewer guard only when the same Bash command contains `KC_REVIEW_POST_APPROVED=1`, typed after the user's explicit post signal.

- Each checklist box (under `## Review checklist`, `## Checklist`, `## Checklist`, `## Investigation checklist` or `## Approach checklist`) is one line of at most 220 characters (`scripts/check-box-length.sh`, CI); longer wording lives in the skill's `references/detail.md` under `### §<id>`.

- Typed-phrase approvals (`approve rework`, `skip ledger`, `approve merge`, `approve prose`): the guard passes only when the command carries its `KC_*=1` token and a message the user typed since the branch's first commit over the default branch holds the phrase (`user_approved` in `lib/hook-input.sh`); on the default branch only the latest typed message counts. A phrase typed before the branch existed never counts. `guard-unchecked-claim.sh` counts the staged diff as read for a commit message, and text inside a commit's `-m` is not read as a command by the publish guards (`without_commit_message` in `lib/hook-input.sh`).

## Decisions

### One file per convention, used when writing and when reviewing

- Before this layout, every convention was stated twice, once as a rule and once as a review reference, and the two drifted (barrels, `null` inside a map, `if` nesting disagreed). Each topic is now one skill holding both halves.

- A reviewer loads its topic through the subagent `skills:` field, which injects the full skill content ([subagents](https://code.claude.com/docs/en/sub-agents)). Measured in this repo on Claude Code 2.1.280: a plugin agent preloads a skill from a different plugin by `plugin:skill` and by bare name, and `${CLAUDE_PLUGIN_ROOT}` inside the preloaded skill expands to the owning plugin's directory, which is how reviewers find the sweep scripts.

### A pointer rule stays, because `paths:` skills do not auto-load

- Skills accept `paths:` ([skills](https://code.claude.com/docs/en/skills)), which suggested the rule copies could go. Measured on 2.1.280: after reading a matching file, a `paths:`-scoped plugin skill's content was not in context; it loads only when the model invokes it. Rules load when a matching file is read ([memory](https://code.claude.com/docs/en/memory)), and plugins cannot ship rules, so `/kc-process:init` still copies them into `.claude/rules/`.

- What changed is that the rules shrank to one pointer file, `rules/kc-conventions.md` ("doing X -> load skill Y"), so the conventions have one copy, in the skills. Earlier versions generated a copy of each skill's rules into `rules/kc-<topic>.md`; `install-rules.sh` removes those stale copies. `init` writes a version stamp that the plugin's hook compares with the installed plugin on a session's first prompt, so stale copies are reported instead of silently kept. The hook also installs the home copy (`~/.claude/rules`) when none exists and refreshes it when stale, since the kit does not work without the copy and asking is a step nobody needs to decide; it never writes a project's files, and `KC_PROCESS_AUTO_INSTALL=0` turns it back to report-only.

### Topics are plugin agents

- Plugins ship subagents from `agents/`, named `plugin:agent` ([plugins](https://code.claude.com/docs/en/plugins)). The documented practices are single responsibility, restricted tools, and a model matched to the task ([subagents](https://code.claude.com/docs/en/sub-agents)). Each topic is read-only (`Read, Grep, Glob, Bash`, plus `Skill` so it can load its topic skill itself if the preload was skipped) and owns one topic.

### Deterministic checks are scripts

- "Prefer scripts for deterministic operations", and for a script that is executed "only the script's output consumes tokens" ([skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices)). Sweeps are scripts with fixture tests, so a broken regex fails CI instead of passing a review. The same goes for line numbers: `conventions/scripts/added-lines.sh` prints every added line with its source line number, and topics cite from it. Measured before it existed, topics read positions out of the saved diff file and cited lines that did not exist in the source.

- Orchestration steps are scripts too, tested against a stub `gh`: `kc-process:init` runs `kc-conventions/scripts/install-rules.sh`, `kc-reviewer:code-review` gathers its diff, scope facts and reply threads with `kc-reviewer/scripts/`, and `kc-reviewer:post-review` validates comment anchors and builds payloads with `build-comment-payloads.sh`.

### Checks sit on the action, never at the end of the turn

- A Stop or SubagentStop hook runs after the person has read the reply, so a reminder or block there only adds "Stop hook reported a problem" and a box-ticking line, and never improves the work. Put a check where it can still change what Claude does: a PreToolUse hook that denies the action it prevents, or UserPromptSubmit or PostToolUse `additionalContext` that reaches Claude before its next action (invisible to the person). An end-of-turn hook stays only for work that has to happen at the end of a turn and neither reminds nor blocks (recording state silently for the next turn). `scripts/check-stop-hooks.sh` holds it in CI: every Stop or SubagentStop hook must be in `.claude/stop-hooks-allowed.txt` with that reason, and a listed script that blocks or reminds fails. `kc-reviewer` once had five blocking Stop hooks; three moved to the action and two record silently.

### Posting is user-invoked and enforced

- Posting is task content, the kind a skill's `disable-model-invocation: true` could keep to user invocation ([skills](https://code.claude.com/docs/en/skills)), but `kc-reviewer:post-review` carries no such flag: Claude loads it before drafting any comment, and what stops a post is the `guard-github-post.sh` hook. Instructions are "context, not enforced configuration"; a PreToolUse hook is what blocks an action ([memory](https://code.claude.com/docs/en/memory), [hooks](https://code.claude.com/docs/en/hooks)).

### kc-autopilot: orchestration is a workflow, judgment is the staff model

- Measured on Claude Code 2.1.292 unless stated.

- **Orchestration is a workflow script.** A unit's loop (engineer, review, triage, QA, verify, fix, ship) is a fixed sequence with fan-out and a bounded number of rounds, which is what a workflow script is for: plain JavaScript that dispatches agents and returns a result, with no model deciding the control flow ([workflows](https://code.claude.com/docs/en/workflows)). The script keeps to the documented rules: a pure-literal `meta` first and no clocks, randomness or `import()`, so a run is resumable. A skill starts it by name: a skill that called the Workflow tool with `spike:s1` started a plugin workflow, and the commit landed only in the worktree it was given (spike S3). Approval-prompt behaviour could not be observed headlessly, so the README tells users to pre-allow `Workflow(kc-autopilot:deliver)` or use auto mode ([permission modes](https://code.claude.com/docs/en/permission-modes)).

- **Judgment is the staff model, and only there.** The decisions a junior cannot be trusted with, the cross-unit approach, each unit's contract and personas, picking among the engineer's approaches and the final proportionality topic, belong to the `run` skill and `kc-autopilot:staff-reviewer`, on `best`. Everything mechanical runs on `sonnet`. Both come from `.claude/autopilot.json` `models` ([model config](https://code.claude.com/docs/en/model-config)), and the skill's own `model: best` applies to that skill's turn only, so the README suggests `/model best` for users who want the main session on it throughout.

- **Workers are plugin agents.** A workflow resolves a plugin agent by `agentType`; the hook input for such an agent carries `agent_type` as `<plugin>:<name>`, here `kc-autopilot:engineer` (spike S1, [subagents](https://code.claude.com/docs/en/sub-agents)). A worktree is chosen by the absolute path in the agent's prompt: both the agents' and the hooks' `cwd` stay at the launch repo, not the worktree (spike S1, confirmed in the e2e run). So `guard.sh` decides on `tool_input` paths and never on `cwd`.

- **Workflow agents cannot spawn agents.** Measured in the e2e run: an agent dispatched from a workflow has no `Agent` tool. `kc-reviewer:code-review` fans out its topics by dispatching agents, so inside a unit it cannot run as written; `deliver.js` runs the topic fan-out itself, using kc-reviewer's gather script and reviewers (found through `scripts/plugin-root.sh`) and aggregating the receipts the same way.

- **QA is a real browser, driven by Bash.** Three parallel runs of a pinned Playwright 1.64.0 script, started within 7 ms of each other, each produced its screenshot with no profile-lock errors, because `launch()` uses a temporary profile per browser (spike S2). So each persona drives its own headless browser against its unit's own app instance, whose port comes from `launch.ports` and whose data must be isolated per unit by the recipe, otherwise `init` sets `max_parallel_units` to 1.

- **The guard is a hook, and a guardrail rather than a sandbox.** Instructions are context; a `PreToolUse` hook is what blocks ([hooks](https://code.claude.com/docs/en/hooks)). `scripts/guard.sh` acts only when `agent_type` starts with `kc-autopilot:`, so it never touches the user's own session or other plugins' agents, and it fails closed for those agents (missing `jq`, unparseable input, a decision slower than its deadline, since a timed-out hook is non-blocking). It reads Bash the way bash does for the cases that matter, joined continuations and allowlisted heredoc bodies, and denies merges and auto-merge, force-pushes and pushes to `main`, edits to run files and the config, skipped or deleted tests, and, for the engineer, risky paths and new dependencies. It cannot see what a script an agent writes and then runs will do. The backstop is the staff reviewer's final check on every diff and the fact that the user merges.

- **Stacks use GitHub's native API, with a fallback.** Units that depend on each other are linked as stacked pull requests through the REST API ([stacks](https://docs.github.com/en/rest/pulls/stacks)), pinned to an API version, not through a `gh` subcommand whose behaviour varies with the installed version. Any failure leaves a plain base-branch chain and says so in the report; nothing is merged to make a stack linear.

- **Cost is real and measured, not estimated.** A 2-unit dry run on the fixture in `plugins/kc-autopilot/tests/e2e/` cost about $6 to $8 and 8 to 12 minutes, with roughly 75 to 110 agents. That path is manual, not in CI, for the reason evals are on demand: it spends model calls.

### Versioning

- `version` lives in each `plugin.json` only; setting it in the marketplace entry too is masked by `plugin.json` without warning ([marketplaces](https://code.claude.com/docs/en/plugin-marketplaces)). `kc-reviewer` declares `kc-conventions` in `dependencies` with a semver range. Releases are tagged `{plugin}--v{version}` with `claude plugin tag`, which dependency resolution reads ([plugin dependencies](https://code.claude.com/docs/en/plugin-dependencies)).

### Tests

- `claude plugin validate --strict` and the script tests run on every PR. `claude plugin eval` suites live in each plugin's `evals/` and run each case with and without the plugin ([plugin evals](https://code.claude.com/docs/en/plugin-evals)); they cost model calls, so they run locally on your own login, and CI runs no model: it checks the `proof.json` each changed case commits (`scripts/run-changed-evals.sh`).

### Other agents

- Skills follow the Agent Skills standard ([skills](https://code.claude.com/docs/en/skills)). Gemini CLI reads workspace and extension skills, and an extension is a `gemini-extension.json` with `skills/` beside it ([Gemini extensions](https://geminicli.com/docs/extensions/reference/)); Antigravity reads `.agents/skills/` and plugin skills under `~/.gemini/antigravity-cli/plugins/<name>/skills/` ([Antigravity](https://antigravity.google/docs/skills)). `scripts/export-agent-skills.sh` copies the kit's skills into any of those. Topic agents and hooks are Claude Code features and do not carry over; other tools run the topics inline from the skills.

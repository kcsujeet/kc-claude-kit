# kc-claude-kit

- Claude Code plugins that make Claude work like a careful engineering team, in any codebase. Install the ones you want; nothing is added to your project.

## How it fits together

| Layer | Plugins | What they do |
|---|---|---|
| When | `kc-process` | Decides when each step happens and stops a skipped one |
| Who | `kc-engineer` · `kc-reviewer` · `kc-qa` | Build · review · try it out, side by side |
| Rules | `kc-handbook` | The checklists everyone works from |

- Each layer uses only the one below it.

## Install

```
/plugin marketplace add kcsujeet/kc-claude-kit
/plugin install kc-process@kc-claude-kit
```

- `kc-process` pulls in `kc-engineer`, `kc-reviewer`, `kc-qa` and `kc-handbook`. Install any other plugin the same way: `/plugin install <name>@kc-claude-kit`.
- On your first prompt, `kc-process` copies one short rule file into `~/.claude/rules/`, so it works in every project. Set `KC_PROCESS_AUTO_INSTALL=0` to opt out, or run `/kc-process:init` to put a copy in one project.
- Stay current: `/plugin` → Marketplaces → `kc-claude-kit` → **Enable auto-update**.

## Start here

| You want to | Type or say |
|---|---|
| Start a task | "start ticket ABC-1" (`kc-process:do-a-task`) |
| Review and fix your own change | `/kc-process:self-correct` |
| Get a PR ready for a human reviewer | `/kc-process:ready-for-human-review` |
| Review someone's PR | "review this PR" (`kc-reviewer:code-review`) |
| Turn findings into PR comments | `/kc-reviewer:comment-on-pr` (on someone else's, posts only after you say so) |

## The plugins

| Plugin | What it does | Needs |
|---|---|---|
| [`kc-dev`](plugins/kc-dev) | Being built to replace the main plugins below. Coding rules that load by themselves when Claude opens a matching file, eleven skills from plan to pull request, and two reviewers | nothing |
| [`kc-handbook`](plugins/kc-handbook) | The standards: one checklist per topic | nothing |
| [`kc-engineer`](plugins/kc-engineer) | Builds: plans the change, finds the cause | kc-handbook |
| [`kc-reviewer`](plugins/kc-reviewer) | Reviews a diff topic by topic, drafts PR comments | kc-handbook |
| [`kc-qa`](plugins/kc-qa) | Tries the change like a user would | kc-handbook |
| [`kc-process`](plugins/kc-process) | When each step happens, and the guards that hold it | the four above |
| [`kc-instructions`](plugins/kc-instructions) | Audits a repo's `CLAUDE.md`, rules, skills and hooks | nothing |
| [`kc-status-bar`](plugins/kc-status-bar) | A status row: model, branch, context, limits, cost (terminal) | nothing |
| [`kc-image-preview`](plugins/kc-image-preview) | Thumbnails of pasted images (terminal, macOS) | nothing |
| [`kc-autopilot`](plugins/kc-autopilot) | Turns an approved plan into PRs (early; try it, don't rely on it) | the main plugins |

## Every skill

- Most load on their own when the topic comes up. You can also type any as `/plugin:skill`.

### kc-handbook: the standards

- [`naming`](plugins/kc-handbook/skills/naming/SKILL.md) · [`structure`](plugins/kc-handbook/skills/structure/SKILL.md) · [`simplicity`](plugins/kc-handbook/skills/simplicity/SKILL.md) · [`clarity`](plugins/kc-handbook/skills/clarity/SKILL.md) · [`correctness`](plugins/kc-handbook/skills/correctness/SKILL.md) · [`testing`](plugins/kc-handbook/skills/testing/SKILL.md) · [`security`](plugins/kc-handbook/skills/security/SKILL.md) · [`performance`](plugins/kc-handbook/skills/performance/SKILL.md) · [`i18n`](plugins/kc-handbook/skills/i18n/SKILL.md) · [`datetime`](plugins/kc-handbook/skills/datetime/SKILL.md) · [`react`](plugins/kc-handbook/skills/react/SKILL.md) · [`rails`](plugins/kc-handbook/skills/rails/SKILL.md) · [`type-safety`](plugins/kc-handbook/skills/type-safety/SKILL.md) · [`error-handling`](plugins/kc-handbook/skills/error-handling/SKILL.md) · [`dependencies`](plugins/kc-handbook/skills/dependencies/SKILL.md)

### kc-engineer: builds

| Skill | Use it to |
|---|---|
| [`assess`](plugins/kc-engineer/skills/assess/SKILL.md) | Check the task is yours, find what already exists, ask only what is the person's call |
| [`reproduce-the-issue`](plugins/kc-engineer/skills/reproduce-the-issue/SKILL.md) | See a problem the way its reporter met it before fixing it |
| [`shape-the-change`](plugins/kc-engineer/skills/shape-the-change/SKILL.md) | Write and compare the design before code (a hook blocks edits until it passes) |
| [`investigate`](plugins/kc-engineer/skills/investigate/SKILL.md) | Find the cause of a production problem from existing records |
| [`staff-frontend-engineer`](plugins/kc-engineer/skills/staff-frontend-engineer/SKILL.md), [`staff-rails-engineer`](plugins/kc-engineer/skills/staff-rails-engineer/SKILL.md) | Build like a staff engineer in that stack |

### kc-reviewer: reviews

| Skill | Use it to |
|---|---|
| [`code-review`](plugins/kc-reviewer/skills/code-review/SKILL.md) | Review a PR, branch or local change; one PASSED or FAILED |
| [`comment-on-pr`](plugins/kc-reviewer/skills/comment-on-pr/SKILL.md) | Write PR comments and replies; on someone else's, post only on your word |

- The [`skeptic`](plugins/kc-reviewer/agents/skeptic.md) agent runs first and asks of every unit the diff adds or grows whether it is needed, belongs there and already exists; then three [`reviewer`](plugins/kc-reviewer/agents/reviewer.md) agents run at once, two for bugs and one for the rules.

### kc-qa: tries it out

| Skill | Checks |
|---|---|
| [`test-the-change`](plugins/kc-qa/skills/test-the-change/SKILL.md) | The finished change works on every surface it has: it looks right (`ui`), a person can use it (`ux`), it works front to back (`e2e`), and an API, job, email or export behaves |
| [`record-video`](plugins/kc-qa/skills/record-video/SKILL.md) | Records the change working: one sharp MP4 with cards, captions and highlights |

### kc-process: when each step happens

| Skill | Use it to |
|---|---|
| [`do-a-task`](plugins/kc-process/skills/do-a-task/SKILL.md) | See the steps of a task and which skill does each |
| [`self-correct`](plugins/kc-process/skills/self-correct/SKILL.md) | Review and test your own change, fix until clean |
| [`ready-for-human-review`](plugins/kc-process/skills/ready-for-human-review/SKILL.md) | Confirm a PR is ready and write its receipt |
| [`look-back`](plugins/kc-process/skills/look-back/SKILL.md) | Turn feedback into lessons |
| [`clean-up`](plugins/kc-process/skills/clean-up/SKILL.md) | Stop and remove what a finished task left behind |
| [`delegate`](plugins/kc-process/skills/delegate/SKILL.md) | Hand work to agents without the cost running away |
| [`init`](plugins/kc-process/skills/init/SKILL.md) | Copy the rules into one project |

### Others

- `kc-instructions`: [`kc-audit`](plugins/kc-instructions/skills/kc-audit/SKILL.md).
- `kc-autopilot`: [`kc-init`](plugins/kc-autopilot/skills/kc-init/SKILL.md), [`kc-run`](plugins/kc-autopilot/skills/kc-run/SKILL.md).

## Make it fit your repo (optional)

| Add this file | To |
|---|---|
| `.claude/review-conventions.md` | Add your own review rules (they win over the built-in ones) |
| `.claude/hand-off-checklist.md` | List what a PR must have before review |
| `.claude/sensitive-paths.txt` | Mark extra paths as risky |
| `.claude/public-paths.txt` | Mark pages a signed-out visitor reaches, so reviews check them signed out |

## Which model does what

- Everything runs on Opus. Agents inherit the main session's model, and reviewer agents run at medium effort. See [`kc-process:delegate`](plugins/kc-process/skills/delegate/SKILL.md).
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

## For contributors

- Plugins only point down: process → roles → handbook. A role never names another role. `scripts/check-skill-composition.sh` enforces it in CI.
- Layout, versions and tests: [`docs/architecture.md`](docs/architecture.md). House rules: [`CLAUDE.md`](CLAUDE.md).

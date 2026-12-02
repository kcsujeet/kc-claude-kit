# kc-claude-kit

- Claude Code plugins that make Claude work like a careful engineering team, in any codebase. Install the ones you want; nothing is added to your project.

## The idea in one picture

```mermaid
flowchart LR
  P["kc-process<br/>when each step happens"] --> E["kc-engineer<br/>builds"]
  P --> R["kc-reviewer<br/>reviews"]
  P --> Q["kc-qa<br/>tries it out"]
  E --> H["kc-handbook<br/>the standards"]
  R --> H
```

- **kc-handbook** is the rulebook: one checklist per topic (naming, testing, security...).
- **kc-engineer**, **kc-reviewer** and **kc-qa** are the people who use it.
- **kc-process** says when each of them acts, and its guards stop a step that was skipped.

## Install

```
/plugin marketplace add kcsujeet/kc-claude-kit
/plugin install kc-process@kc-claude-kit
```

- `kc-process` pulls in `kc-engineer`, `kc-reviewer`, `kc-qa` and `kc-handbook`. Install any other plugin the same way: `/plugin install <name>@kc-claude-kit`.
- On your first prompt, `kc-process` copies two short rule files into `~/.claude/rules/` so they load everywhere. Set `KC_PROCESS_AUTO_INSTALL=0` to opt out, or run `/kc-process:init` to put a copy in one project.
- Stay current: `/plugin` → Marketplaces → `kc-claude-kit` → **Enable auto-update**.

## Start here

| You want to | Type or say |
|---|---|
| Start a task | "start ticket ABC-1" (`kc-process:do-a-task`) |
| Review and fix your own change | `/kc-process:self-correct` |
| Get a PR ready for a human reviewer | `/kc-process:ready-for-human-review` |
| Review someone's PR | "review this PR" (`kc-reviewer:code-review`) |
| Turn findings into PR comments | `/kc-reviewer:post-review` (posts only after you say so) |

## The plugins

| Plugin | What it does | Needs |
|---|---|---|
| [`kc-handbook`](plugins/kc-handbook) | The standards: one checklist per topic | nothing |
| [`kc-engineer`](plugins/kc-engineer) | Builds: plans the change, finds the cause, checks claims | kc-handbook |
| [`kc-reviewer`](plugins/kc-reviewer) | Reviews a diff topic by topic, drafts PR comments | kc-handbook |
| [`kc-qa`](plugins/kc-qa) | Tries the change like a user would | nothing |
| [`kc-process`](plugins/kc-process) | When each step happens, and the guards that hold it | the four above |
| [`kc-instructions`](plugins/kc-instructions) | Audits a repo's `CLAUDE.md`, rules, skills and hooks | nothing |
| [`kc-usage-band`](plugins/kc-usage-band) | A status row: model, branch, context, limits, cost (terminal) | nothing |
| [`kc-image-preview`](plugins/kc-image-preview) | Thumbnails of pasted images (terminal, macOS) | nothing |
| [`kc-autopilot`](plugins/kc-autopilot) | Turns an approved plan into PRs (early; try it, don't rely on it) | the main plugins |

## Every skill

- Most load on their own when the topic comes up. You can also type any as `/plugin:skill`.

### kc-handbook: the standards

- [`naming`](plugins/kc-handbook/skills/naming/SKILL.md) · [`structure`](plugins/kc-handbook/skills/structure/SKILL.md) · [`simplicity`](plugins/kc-handbook/skills/simplicity/SKILL.md) · [`clarity`](plugins/kc-handbook/skills/clarity/SKILL.md) · [`correctness`](plugins/kc-handbook/skills/correctness/SKILL.md) · [`testing`](plugins/kc-handbook/skills/testing/SKILL.md) · [`security`](plugins/kc-handbook/skills/security/SKILL.md) · [`performance`](plugins/kc-handbook/skills/performance/SKILL.md) · [`i18n`](plugins/kc-handbook/skills/i18n/SKILL.md) · [`datetime`](plugins/kc-handbook/skills/datetime/SKILL.md) · [`react`](plugins/kc-handbook/skills/react/SKILL.md) · [`rails`](plugins/kc-handbook/skills/rails/SKILL.md) · [`type-safety`](plugins/kc-handbook/skills/type-safety/SKILL.md) · [`error-handling`](plugins/kc-handbook/skills/error-handling/SKILL.md) · [`dependencies`](plugins/kc-handbook/skills/dependencies/SKILL.md)

### kc-engineer: builds

| Skill | Use it to |
|---|---|
| [`assess`](plugins/kc-engineer/skills/assess/SKILL.md) | Reproduce a problem before fixing it |
| [`shape-the-change`](plugins/kc-engineer/skills/shape-the-change/SKILL.md) | Write and compare the design before code (a hook blocks edits until it passes) |
| [`investigate`](plugins/kc-engineer/skills/investigate/SKILL.md) | Find the cause of a production problem from existing records |
| [`check-claims`](plugins/kc-engineer/skills/check-claims/SKILL.md) | Check something is true before saying it |
| [`kaizen`](plugins/kc-engineer/skills/kaizen/SKILL.md) | Leave what you touched better |
| [`staff-frontend-engineer`](plugins/kc-engineer/skills/staff-frontend-engineer/SKILL.md), [`staff-rails-engineer`](plugins/kc-engineer/skills/staff-rails-engineer/SKILL.md) | Build like a staff engineer in that stack |

### kc-reviewer: reviews

| Skill | Use it to |
|---|---|
| [`code-review`](plugins/kc-reviewer/skills/code-review/SKILL.md) | Review a PR, branch or local change; one PASSED or FAILED |
| [`post-review`](plugins/kc-reviewer/skills/post-review/SKILL.md) | Draft PR comments and replies; post only on your word |

- The [`reviewer`](plugins/kc-reviewer/agents/reviewer.md) agent grades each topic. By default one runs per topic at once; set `KC_REVIEW_MODE=sequential` for one agent doing all topics (cheaper, slower).

### kc-qa: tries it out

| Skill | Checks |
|---|---|
| [`ui`](plugins/kc-qa/skills/ui/SKILL.md) | It looks right in every state |
| [`ux`](plugins/kc-qa/skills/ux/SKILL.md) | A person can actually use it |
| [`e2e`](plugins/kc-qa/skills/e2e/SKILL.md) | It works front to back |

### kc-process: when each step happens

| Skill | Use it to |
|---|---|
| [`do-a-task`](plugins/kc-process/skills/do-a-task/SKILL.md) | See the steps of a task and which skill does each |
| [`self-correct`](plugins/kc-process/skills/self-correct/SKILL.md) | Review and QA your own change, fix until clean |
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

- The strongest model decides; a cheaper one does the hands-on work. See [`kc-process:delegate`](plugins/kc-process/skills/delegate/SKILL.md).

```mermaid
flowchart TD
  M["Main session<br/>Opus or Fable · high<br/>plans and routes work"]
  T["Task and review sessions<br/>Opus · medium<br/>assess, judge, decide"]
  X["Mechanical sessions<br/>Sonnet · medium<br/>exact steps, e.g. cleanup"]
  H["Hands-on agents<br/>Sonnet<br/>code, tests, walks"]
  G["Reviewer agent<br/>Sonnet<br/>grades topics box by box"]
  U["Unnamed agents<br/>Opus (default)<br/>no model named"]
  M --> T
  M --> X
  T --> H
  T --> G
  T --> U
  classDef decide fill:#dbeafe,stroke:#1d4ed8,color:#1e3a8a
  classDef execute fill:#f3f4f6,stroke:#6b7280,color:#111827
  class M,T,U decide
  class X,H,G execute
```

## For contributors

- Plugins only point down: process → roles → handbook. A role never names another role. `scripts/check-skill-composition.sh` enforces it in CI.
- Layout, versions and tests: [`docs/architecture.md`](docs/architecture.md). House rules: [`CLAUDE.md`](CLAUDE.md).

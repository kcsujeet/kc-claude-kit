# kc-claude-kit

A personal [Claude Code](https://code.claude.com/docs) toolkit that works in any codebase, built like a small team: a handbook of standards, roles that use it, and a process that decides who acts when. Everything is a Claude Code plugin; install the ones you want and add nothing to your project.

## The team

- **A handbook of standards (`kc-handbook`).** One checklist skill per topic: naming, structure, testing, security and the rest. Claude ticks the boxes while writing; the reviewer ticks the same boxes.
- **Roles that use it.** `kc-engineer` builds (the staff engineer roles, assess, shape the change, investigate, check claims, kaizen). `kc-reviewer` judges a diff (one reviewer agent grades the topics, scripts count every receipt). `kc-qa` sees it work (the UI, whether a person can use it, end to end).
- **A process that decides who acts when (`kc-process`).** The order of work from assess to look-back, self-correct and hand-off, and the records, receipts and guards that hold the order: a guard blocks an unreviewed push, an unapproved post or a merge on a red round.

## Install

- Add the marketplace, then install what you want. Dependencies come with each plugin:

```
/plugin marketplace add kcsujeet/kc-claude-kit
/plugin install kc-process@kc-claude-kit
/plugin install kc-engineer@kc-claude-kit
/plugin install kc-reviewer@kc-claude-kit
/plugin install kc-qa@kc-claude-kit
/plugin install kc-handbook@kc-claude-kit
```

- Others: `kc-instructions`, `kc-usage-band`, `kc-image-preview` and `kc-autopilot` install the same way (`/plugin install <name>@kc-claude-kit`).
- `kc-process` brings `kc-engineer`, `kc-reviewer`, `kc-qa` and, through them, `kc-handbook`. On your first prompt its hook copies two small rules into `~/.claude/rules/` (a pointer rule that names the skill to load for each kind of work, and an always-on rule with reply habits), so they load in every project. Set `KC_PROCESS_AUTO_INSTALL=0` to opt out. To commit a copy into one project, run `/kc-process:init` there.
- To stay current, turn on auto-update: `/plugin`, the Marketplaces tab, `kc-claude-kit`, **Enable auto-update**.
- `kc-autopilot` turns an approved plan into pull requests; it is young, so install it only to try it.

## Plugins and what is in them

```
kc-handbook   what good work is (depends on nothing)
  skills   naming, structure, simplicity, clarity, correctness, testing, security,
           performance, i18n, datetime, react, rails, type-safety, error-handling, dependencies
kc-engineer   builds (depends on kc-handbook)
  skills   staff-frontend-engineer, staff-rails-engineer, assess, shape-the-change,
           investigate, check-claims, kaizen
  hooks    a source edit needs a written shape; an investigation needs its write-up
kc-reviewer   judges a diff (depends on kc-handbook)
  skills   code-review, post-review
  agents   reviewer
  hooks    GitHub posts need the user's say-so and a walked review
kc-qa         sees it work (depends on nothing)
  skills   ui, ux, e2e
kc-process    decides who acts when (depends on kc-engineer, kc-reviewer, kc-qa)
  skills   do-a-task, self-correct, ready-for-human-review, look-back, clean-up, delegate, init
  hooks    guards for hand-offs, merges and lessons; reminders; the always-on rules
```

## Links point one way

- process -> roles (engineer, reviewer, qa) -> handbook. A plugin's skills and agents name only plugins below it.
- A role never names another role, and the handbook names nothing above it. `scripts/check-skill-composition.sh` (CI) fails a link that points up or across and prints its file and line.
- Skills are written `plugin:skill`, for example `kc-handbook:naming`, `kc-engineer:assess`, `kc-reviewer:code-review`, `kc-qa:ui`, `kc-process:do-a-task`.

## How a review runs

- `kc-reviewer:code-review` selects the topics a diff needs by script, then dispatches the one `kc-reviewer:reviewer` agent. The reviewer loads each topic's handbook skill and returns one `TOPIC:` block per topic, a verdict and evidence for every box.
- **Parallel (default):** one reviewer dispatch per topic, all at once. Faster.
- **Sequential:** one reviewer dispatch given every topic. Cheaper, slower.
- `KC_REVIEW_MODE` (in the environment or a settings file's `env`, a project's over your user one) picks the shape; `--mode` overrides it for one run. `review-mode.sh` only picks the shape; the session grades no topic itself.
- `verify-topic-blocks.sh` checks every block and its output is the verification record in both shapes. The result is one PASSED or FAILED in chat. Nothing is posted without your say-so.

## Start here

| When | Type or say | What happens |
|---|---|---|
| You want your own change reviewed and fixed | `/kc-process:self-correct` | Review and QA of your change, committed or not, fixes with tests until clean, a short list left for you. |
| Your PR is about to go to a reviewer | `/kc-process:ready-for-human-review` | Is it ready for a human reviewer: the review matches the content, the hand-off graded, the receipt written. |
| You review a PR (or want yours checked) | "review this PR" | `kc-reviewer:code-review` reports PASSED or FAILED, one line per finding. |
| You want findings as PR comments | `/kc-reviewer:post-review` | Drafts short comments, shows them, posts only after you say so. |
| You start a task | "start ticket ABC-1" | `kc-process:do-a-task` gives the order of work and the skill that holds each step. |

## Who runs on which model

- Strongest model decides; mid model executes work it is handed. Details in [`kc-process:delegate`](plugins/kc-process/skills/delegate/SKILL.md).

```mermaid
flowchart TD
  M["Main session<br/>Opus or Fable · high<br/>orchestrates, routes work"]
  T["Ticket and review sessions<br/>Opus · medium<br/>assess, judge, draft, decide"]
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

## The other plugins

- [`kc-autopilot`](plugins/kc-autopilot) (young): `kc-run` turns an approved plan into pull requests; its workflow dispatches `kc-reviewer:reviewer` and persona QA for each unit. Uses `kc-process`, `kc-reviewer`, `kc-handbook` and `kc-qa`.
- [`kc-instructions`](plugins/kc-instructions): `kc-audit` reviews a repo's Claude setup: what belongs in `CLAUDE.md`, a rule, a skill or a hook.
- [`kc-usage-band`](plugins/kc-usage-band): a status row above the prompt with model, branch, context, rate limits and cost. Terminal only.
- [`kc-image-preview`](plugins/kc-image-preview): thumbnails of images you paste into the prompt. Terminal on macOS only.

## Every skill, in one line

- Most start on their own when the topic comes up; you can type any as `/plugin:skill`.

- **[`kc-handbook`](plugins/kc-handbook):** [`naming`](plugins/kc-handbook/skills/naming/SKILL.md), [`structure`](plugins/kc-handbook/skills/structure/SKILL.md), [`simplicity`](plugins/kc-handbook/skills/simplicity/SKILL.md), [`clarity`](plugins/kc-handbook/skills/clarity/SKILL.md), [`correctness`](plugins/kc-handbook/skills/correctness/SKILL.md), [`testing`](plugins/kc-handbook/skills/testing/SKILL.md), [`security`](plugins/kc-handbook/skills/security/SKILL.md), [`performance`](plugins/kc-handbook/skills/performance/SKILL.md), [`i18n`](plugins/kc-handbook/skills/i18n/SKILL.md), [`datetime`](plugins/kc-handbook/skills/datetime/SKILL.md), [`react`](plugins/kc-handbook/skills/react/SKILL.md), [`rails`](plugins/kc-handbook/skills/rails/SKILL.md), [`type-safety`](plugins/kc-handbook/skills/type-safety/SKILL.md), [`error-handling`](plugins/kc-handbook/skills/error-handling/SKILL.md), [`dependencies`](plugins/kc-handbook/skills/dependencies/SKILL.md).
- **[`kc-engineer`](plugins/kc-engineer):** [`staff-frontend-engineer`](plugins/kc-engineer/skills/staff-frontend-engineer/SKILL.md) and [`staff-rails-engineer`](plugins/kc-engineer/skills/staff-rails-engineer/SKILL.md) (built from the handbook topics), [`assess`](plugins/kc-engineer/skills/assess/SKILL.md) (reproduce first, every reader of the broken value), [`shape-the-change`](plugins/kc-engineer/skills/shape-the-change/SKILL.md) (write and compare the design before code; a hook blocks source edits until it passes), [`investigate`](plugins/kc-engineer/skills/investigate/SKILL.md) (production problems from existing records), [`check-claims`](plugins/kc-engineer/skills/check-claims/SKILL.md) (check a claim before stating it), [`kaizen`](plugins/kc-engineer/skills/kaizen/SKILL.md) (leave what you touched better).
- **[`kc-reviewer`](plugins/kc-reviewer):** [`code-review`](plugins/kc-reviewer/skills/code-review/SKILL.md) (review a PR, branch or changes, walking every changed behaviour), [`post-review`](plugins/kc-reviewer/skills/post-review/SKILL.md) (draft PR comments and replies, post on your signal); agent [`reviewer`](plugins/kc-reviewer/agents/reviewer.md).
- **[`kc-qa`](plugins/kc-qa):** [`ui`](plugins/kc-qa/skills/ui/SKILL.md) (the change rendered, every state), [`ux`](plugins/kc-qa/skills/ux/SKILL.md) (a person can use it), [`e2e`](plugins/kc-qa/skills/e2e/SKILL.md) (every layer, front to back).
- **[`kc-process`](plugins/kc-process):** [`do-a-task`](plugins/kc-process/skills/do-a-task/SKILL.md) (the order of work, assess to look-back), [`self-correct`](plugins/kc-process/skills/self-correct/SKILL.md) (review and QA your own change and fix every finding until clean), [`ready-for-human-review`](plugins/kc-process/skills/ready-for-human-review/SKILL.md) (receipt and hand-off), [`look-back`](plugins/kc-process/skills/look-back/SKILL.md) (feedback to lessons), [`clean-up`](plugins/kc-process/skills/clean-up/SKILL.md) (stop, remove and report after hand-off), [`delegate`](plugins/kc-process/skills/delegate/SKILL.md) (hand work to agents without the cost running away), [`init`](plugins/kc-process/skills/init/SKILL.md) (copy the rules into a project).
- **[`kc-instructions`](plugins/kc-instructions):** [`kc-audit`](plugins/kc-instructions/skills/kc-audit/SKILL.md). **[`kc-autopilot`](plugins/kc-autopilot):** [`kc-init`](plugins/kc-autopilot/skills/kc-init/SKILL.md), [`kc-run`](plugins/kc-autopilot/skills/kc-run/SKILL.md).
- `kc-usage-band` and `kc-image-preview` have no skills.

## Make it yours

- Four optional files in your repo teach the kit what it cannot know:

| File | What it adds |
|---|---|
| `.claude/review-conventions.md` | Your project's review rules. They win over the built-in ones. |
| `.claude/hand-off-checklist.md` | What to check before a PR goes to review: description, ticket, linked PRs. |
| `.claude/sensitive-paths.txt` | Paths to treat as risky, beyond the built-in list. |
| `.claude/public-paths.txt` | Paths a signed-out visitor reaches (one extended regex per line); a change to one makes the review walk the page signed out. |

## More detail

- Layout, conventions, versioning and tests: [`docs/architecture.md`](docs/architecture.md).

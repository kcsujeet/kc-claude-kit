# kc-claude-kit

A personal [Claude Code](https://code.claude.com/docs) toolkit that works in any codebase. It teaches Claude how to write code, reviews code against the same rules, and checks the work in the running app before calling it done. Everything is a Claude Code plugin; install the ones you want and add nothing to your project.

## Install

- Add the marketplace, then install what you want:

```
/plugin marketplace add kcsujeet/kc-claude-kit
/plugin install kc-reviewer@kc-claude-kit
/plugin install kc-verify@kc-claude-kit
/plugin install kc-instructions@kc-claude-kit
/plugin install kc-usage-band@kc-claude-kit
/plugin install kc-image-preview@kc-claude-kit
```

- `kc-reviewer` brings `kc-conventions` with it. On your first prompt its hook copies two small rules into `~/.claude/rules/` (a pointer rule that names the skill to load for each kind of work, and an always-on rule with reply habits), so they load in every project. Set `KC_PROCESS_AUTO_INSTALL=0` to opt out. To commit a copy into one project, run `/kc-process:init` there.
- `KC_REVIEW_MODE` (in the environment or a settings file's `env`, a project's over your user one) picks how `kc-reviewer:code-review` runs its topics: `parallel` (default, one agent per topic) or `sequential` (the session grades each topic itself, no agent dispatches, slower). `--mode` overrides it for one run.

- `kc-autopilot` is a work in progress; install it only to try it: `/plugin install kc-autopilot@kc-claude-kit`.

- To stay current, turn on auto-update: `/plugin`, the Marketplaces tab, `kc-claude-kit`, **Enable auto-update**.

## Plugins

| Plugin | What it is for | When you would use it |
|---|---|---|
| [`kc-reviewer`](plugins/kc-process) | Code review: `kc-reviewer:code-review`, `kc-process:self-correct`, `kc-process:ready-for-human-review`, `kc-reviewer:post-review`, plus the hooks that guard pushes, merges and posts. | Every PR. |
| [`kc-conventions`](plugins/kc-process) | The coding rules (one checklist skill per topic) and the process skills (assess, shape, look back). | Always on; installed with `kc-reviewer`. |
| [`kc-verify`](plugins/kc-process) | QA: the change in the running app, whether a person can use it, end to end. | Any change a person sees. |
| [`kc-instructions`](plugins/kc-instructions) | Audits a repo's Claude setup: what belongs in `CLAUDE.md`, a rule, a skill or a hook. | Once per repo. |
| [`kc-usage-band`](plugins/kc-usage-band) | A status row above the prompt: model, branch, context, rate limits, cost. | Always on. Terminal only. |
| [`kc-image-preview`](plugins/kc-image-preview) | Thumbnails of images you paste into the prompt. | Always on. Terminal on macOS only. |
| [`kc-autopilot`](plugins/kc-autopilot) 🚧 | Work in progress: turns an approved plan into pull requests. | Not ready for everyday use. |

## How it works

- **Rules are checklists.** Each topic skill in `kc-conventions` is a list of one-line boxes. Claude ticks them while writing; review ticks the same boxes.
- **A pointer rule loads the skill.** "Doing X, load skill Y" is the only rule text loaded while you work; the skill loads when the work needs it.
- **Review is one agent per topic.** `kc-reviewer:code-review` runs the reviewers, scripts count every receipt, and the result is one PASSED or FAILED in chat. Nothing is posted without your say-so.
- **Hooks hold what must not be skipped.** A guard blocks an unreviewed push, an unapproved post or a merge on a red round; it costs nothing until it fires.
- **Your own change is reviewed and fixed by you first.** `kc-process:self-correct` runs `kc-reviewer:code-review` (which includes the one QA walk) on your change, committed or not, fixes every finding in rounds and proves each fix with a test. `kc-process:ready-for-human-review` then answers whether a human reviewer can take it: the review matches the content, the hand-off checklist and CI's commands pass, a receipt is written.

## Start here

| When | Type or say | What happens |
|---|---|---|
| You want your own change reviewed and fixed | `/kc-process:self-correct` | Review and QA of your change, committed or not, fixes with tests until clean, a short list left for you. |
| Your PR is about to go to a reviewer | `/kc-process:ready-for-human-review` | Is it ready for a human reviewer: the review matches the content, the hand-off graded, the receipt written. |
| You review a PR (or want yours checked) | "review this PR" | `kc-reviewer:code-review` reports PASSED or FAILED, one line per finding. |
| You want findings as PR comments | `/kc-reviewer:post-review` | Drafts short comments, shows them, posts only after you say so. |

## Who runs on which model

- Strongest model decides; mid model executes work it is handed. Details in [`kc-process:delegate`](plugins/kc-process/skills/delegate/SKILL.md).

```mermaid
flowchart TD
  M["Main session<br/>Opus or Fable · high<br/>orchestrates, routes work"]
  T["Ticket and review sessions<br/>Opus · medium<br/>assess, judge, draft, decide"]
  X["Mechanical sessions<br/>Sonnet · medium<br/>exact steps, e.g. cleanup"]
  H["Hands-on agents<br/>Sonnet<br/>code, tests, walks"]
  G["Reviewer agent<br/>Sonnet<br/>grade one checklist"]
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

## Every skill, in one line

- Most start on their own when the topic comes up; you can type any as `/plugin:skill`.

- **[`kc-reviewer`](plugins/kc-process):** [`kc-reviewer:code-review`](plugins/kc-reviewer/skills/code-review/SKILL.md) (review a PR, branch or changes, walking every changed behaviour: the one QA, own PRs and others'), [`kc-process:ready-for-human-review`](plugins/kc-process/skills/ready-for-human-review/SKILL.md) (is this change ready for a human reviewer: receipt and hand-off), [`kc-process:self-correct`](plugins/kc-process/skills/self-correct/SKILL.md) (review and QA your own change and fix every finding until clean), [`kc-reviewer:post-review`](plugins/kc-reviewer/skills/post-review/SKILL.md) (draft PR comments and replies, post on your signal).

- **[`kc-verify`](plugins/kc-process):** [`kc-qa:ui`](plugins/kc-qa/skills/ui/SKILL.md) (the change rendered, every state), [`kc-qa:ux`](plugins/kc-qa/skills/ux/SKILL.md) (a person can use it), [`kc-qa:e2e`](plugins/kc-qa/skills/e2e/SKILL.md) (every layer, front to back).

- **[`kc-conventions`](plugins/kc-process), topics:** [`kc-handbook:naming`](plugins/kc-handbook/skills/naming/SKILL.md), [`kc-handbook:clarity`](plugins/kc-handbook/skills/clarity/SKILL.md), [`kc-handbook:structure`](plugins/kc-handbook/skills/structure/SKILL.md), [`kc-handbook:simplicity`](plugins/kc-handbook/skills/simplicity/SKILL.md), [`kc-handbook:correctness`](plugins/kc-handbook/skills/correctness/SKILL.md), [`kc-handbook:testing`](plugins/kc-handbook/skills/testing/SKILL.md), [`kc-handbook:datetime`](plugins/kc-handbook/skills/datetime/SKILL.md), [`kc-handbook:security`](plugins/kc-handbook/skills/security/SKILL.md), [`kc-handbook:i18n`](plugins/kc-handbook/skills/i18n/SKILL.md), [`kc-handbook:react`](plugins/kc-handbook/skills/react/SKILL.md), [`kc-handbook:rails`](plugins/kc-handbook/skills/rails/SKILL.md), [`kc-handbook:type-safety`](plugins/kc-handbook/skills/type-safety/SKILL.md), [`kc-handbook:error-handling`](plugins/kc-handbook/skills/error-handling/SKILL.md), [`kc-handbook:performance`](plugins/kc-handbook/skills/performance/SKILL.md), [`kc-handbook:dependencies`](plugins/kc-handbook/skills/dependencies/SKILL.md).

- **[`kc-conventions`](plugins/kc-process), process:** [`kc-process:do-a-task`](plugins/kc-process/skills/do-a-task/SKILL.md) (the order of work, assess to look-back), [`kc-engineer:assess`](plugins/kc-engineer/skills/assess/SKILL.md) (reproduce first, every reader of the broken value), [`kc-engineer:shape-the-change`](plugins/kc-engineer/skills/shape-the-change/SKILL.md) (write and compare the design before code; a hook blocks source edits until it passes), [`kc-engineer:investigate`](plugins/kc-engineer/skills/investigate/SKILL.md) (production problems from existing records), [`kc-process:look-back`](plugins/kc-process/skills/look-back/SKILL.md) (feedback to lessons), [`kc-process:clean-up`](plugins/kc-process/skills/clean-up/SKILL.md) (stop, remove and report after hand-off), [`kc-engineer:kaizen`](plugins/kc-engineer/skills/kaizen/SKILL.md) (leave what you touched better: measure, find a better way, trim), roles [`kc-engineer:staff-frontend-engineer`](plugins/kc-engineer/skills/staff-frontend-engineer/SKILL.md) and [`kc-engineer:staff-rails-engineer`](plugins/kc-engineer/skills/staff-rails-engineer/SKILL.md) (built from the topic skills), [`kc-engineer:check-claims`](plugins/kc-engineer/skills/check-claims/SKILL.md) (check a claim before stating it), [`kc-process:delegate`](plugins/kc-process/skills/delegate/SKILL.md) (hand work to agents without the cost running away), [`kc-process:init`](plugins/kc-process/skills/init/SKILL.md) (copy the rules into a project).

- **[`kc-instructions`](plugins/kc-instructions):** [`kc-audit`](plugins/kc-instructions/skills/kc-audit/SKILL.md) (review a repo's Claude instructions). **[`kc-autopilot`](plugins/kc-autopilot) 🚧:** [`kc-process:init`](plugins/kc-autopilot/skills/kc-init/SKILL.md), [`kc-run`](plugins/kc-autopilot/skills/kc-run/SKILL.md).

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

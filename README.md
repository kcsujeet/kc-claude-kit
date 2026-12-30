# kc-claude-kit

- Claude Code plugins that make Claude work like a careful software engineer, in any codebase.
- Nothing is added to your project.

## Start here

```
/plugin marketplace add kcsujeet/kc-claude-kit
/plugin install kc-dev@kc-claude-kit
```

- Then ask as you normally would. Claude picks the skill.

| Say | What happens |
|---|---|
| "fix this bug", "build this", a ticket link | The whole task, from plan to pull request ([`do-a-task`](plugins/kc-dev/skills/do-a-task/SKILL.md)) |
| "plan this" | A plan you say yes to before any code ([`plan`](plugins/kc-dev/skills/plan/SKILL.md)) |
| "why does this fail?" | The cause, seen happening, before any fix ([`debug`](plugins/kc-dev/skills/debug/SKILL.md)) |
| "refactor this", "it keeps breaking" | The hard-to-change code rebuilt, and compared with the old one ([`refactor`](plugins/kc-dev/skills/refactor/SKILL.md)) |
| "make it faster" | Where the time goes, then a fix for that ([`optimize`](plugins/kc-dev/skills/optimize/SKILL.md)) |
| "review this PR" | The problems found, in chat ([`review`](plugins/kc-dev/skills/review/SKILL.md)) |
| "does this work?" | The change tried out the way a user would ([`test`](plugins/kc-dev/skills/test/SKILL.md)) |
| "open a PR" | One review, the fixes, the checks, the pull request ([`finish`](plugins/kc-dev/skills/finish/SKILL.md)) |

- The rest: [`record-change-walkthrough`](plugins/kc-dev/skills/record-change-walkthrough/SKILL.md), [`comment-on-pr`](plugins/kc-dev/skills/comment-on-pr/SKILL.md), [`write-for-humans`](plugins/kc-dev/skills/write-for-humans/SKILL.md), [`write-lessons`](plugins/kc-dev/skills/write-lessons/SKILL.md), [`clean-up`](plugins/kc-dev/skills/clean-up/SKILL.md).

## What else it does

- **Coding rules load by themselves.** When Claude opens a file, it gets the [rules](plugins/kc-dev/rules) for that kind of file.
- **It stops four things:** a merge without your yes, a post on someone else's pull request without your yes, a pull request whose code was not reviewed and tried, and a private name going to a public repo. The names come from a list you write in `~/.claude/kc-client-terms.txt`.
- **It follows your repo.** Your pull request template counts, and so does `.claude/hand-off-checklist.md` if you add one: a list of what every pull request must have.

## Also here

- [`kc-status-bar`](plugins/kc-status-bar) shows the model, the branch and your usage limits: `/plugin install kc-status-bar@kc-claude-kit`.
- Keep them up to date: `/plugin` → Marketplaces → `kc-claude-kit` → **Enable auto-update**.

## Changing the kit

- House rules: [`CLAUDE.md`](CLAUDE.md). How it is built and tested: [`docs/architecture.md`](docs/architecture.md). What changed: [`CHANGELOG.md`](CHANGELOG.md).

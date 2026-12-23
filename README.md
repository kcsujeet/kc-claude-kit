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
| "make it faster" | Where the time goes, then a fix for that ([`optimize`](plugins/kc-dev/skills/optimize/SKILL.md)) |
| "review this PR" | The problems found, in chat ([`review`](plugins/kc-dev/skills/review/SKILL.md)) |
| "does this work?" | The change tried out the way a user would ([`test`](plugins/kc-dev/skills/test/SKILL.md)) |
| "open a PR" | One review, the fixes, the checks, the pull request ([`finish`](plugins/kc-dev/skills/finish/SKILL.md)) |

- The rest: [`record-video`](plugins/kc-dev/skills/record-video/SKILL.md), [`comment-on-pr`](plugins/kc-dev/skills/comment-on-pr/SKILL.md), [`write-for-humans`](plugins/kc-dev/skills/write-for-humans/SKILL.md), [`write-lessons`](plugins/kc-dev/skills/write-lessons/SKILL.md), [`clean-up`](plugins/kc-dev/skills/clean-up/SKILL.md).

## What else it does

- **Coding rules load by themselves.** When Claude opens a file, it gets the [rules](plugins/kc-dev/rules) for that kind of file.
- **It stops three things:** a merge without your yes, a post on someone else's pull request without your yes, and a private name going to a public repo. The names come from a list you write in `~/.claude/kc-client-terms.txt`.
- **It follows your repo.** Your pull request template counts, and so does `.claude/hand-off-checklist.md` if you add one: a list of what every pull request must have.

## Other plugins

| Plugin | What it does |
|---|---|
| [`kc-status-bar`](plugins/kc-status-bar) | Shows the model, the branch and your usage limits |
| [`kc-instructions`](plugins/kc-instructions) | Checks a repo's Claude instructions: what to keep, move or drop |
| [`kc-autopilot`](plugins/kc-autopilot) | Turns an approved plan into pull requests. Early: try it, don't rely on it |

- Keep them up to date: `/plugin` → Marketplaces → `kc-claude-kit` → **Enable auto-update**.

## Already using `kc-process`?

- `kc-process`, `kc-engineer`, `kc-reviewer`, `kc-qa` and `kc-handbook` are the older version of `kc-dev`. They still work and stay until `kc-dev` replaces them.
- They are stricter: they hold edits until you approve a plan, and a push until the change is reviewed.

## Changing the kit

- House rules: [`CLAUDE.md`](CLAUDE.md). How it is built and tested: [`docs/architecture.md`](docs/architecture.md). What changed: [`CHANGELOG.md`](CHANGELOG.md).

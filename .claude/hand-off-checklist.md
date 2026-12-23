---
drafts: true
public: true
---

# Hand-off checklist

- Read by `kc-dev:finish` before a pull request here is opened. This repo is public and its rules apply to any codebase, so most pull requests carry a lesson learned on some other project: these boxes check the lesson left that project behind. The rules behind them are in `CLAUDE.md`.

## The lesson is general

- [ ] The rule names the habit that catches the whole class of mistake, not the fix for the case that taught it. Test: a reader on a different stack and domain can apply it.
- [ ] Nothing the case brought with it narrows the rule: no single API shape, library, framework, UI element or data type in the rule itself. A page for one stack gets a lesson only when it truly is about that stack.
- [ ] The case appears as one example among several, labelled as an example.
- [ ] An existing rule that should have caught it was widened instead of adding a narrower one beside it.
- [ ] Each lesson sits on the rules page for that kind of file, in the skill whose description already covers it, or in a new skill.
- [ ] Every skill, agent, hook and script the PR adds or changes works in a repo with nothing added for the kit (`CLAUDE.md`, "Plugins stand alone").

## Nothing names where it came from

- [ ] No company, product, repo, ticket id, person, file path, class or component name, or domain term from the source project, in the files, commit messages, PR title or PR description.
- [ ] Examples use a neutral domain (a shop, its storefronts and orders) and placeholder ids (`ABC-1`).

## It reaches people

- [ ] Each changed plugin's `plugin.json` version is raised by the level `CLAUDE.md`'s Versions section gives. CI checks that it went up, not the level.
- [ ] `CHANGELOG.md` has the entry, with the same version.
- [ ] The PR description is short: what changed and why, how to test, evidence. For a lesson, the class of mistake in one sentence and two or three other cases it catches. Screenshots or a video for a visible change.

## It is proven

- [ ] Each part a script can decide is a script with a test, every new branch broken once to see a test fail.
- [ ] A skill, reference, agent or rules page that grew has a `held-by: <path>` line in the description for each test or eval file that holds the new text.
- [ ] An eval case the change adds or changes has a passing `proof.json` from `scripts/run-changed-evals.sh`.
- [ ] No Stop or SubagentStop hook reminds or blocks (`scripts/check-stop-hooks.sh`).
- [ ] A change that adds a hook, a skill, an agent or a step that sends agents states its token cost: `scripts/check-always-on.sh` before and after, and how many agents it adds per run.

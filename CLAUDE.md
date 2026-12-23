# CLAUDE.md

This repo is public. Anyone can install and read these plugins.

## Examples stay neutral

- Rules here are often learned on other projects. Write the lesson, never the project.

- No names, ticket ids, people, repo or file paths, class or component names, or domain details from the project a rule came from. That covers files, commit messages, PR titles and PR descriptions.
- Examples use a neutral domain (a shop, its storefronts and orders) and placeholder ids (`ABC-1`).
- Before committing or editing a PR, read the diff and the PR text for anything that names where a lesson came from, and rewrite it.

## Rules stay general

- A lesson arrives as one case. The rule is the habit that catches the whole class. Before writing it, strip what the case brought with it.

- No one API shape (query params, includes, REST verbs), library (`lodash`), framework name or UI element (a picker, when the habit covers every read).
- State the principle at the widest scope it holds. Keep the case as one example among several ("a list, table, picker, search or count").
- Examples show the idea in plain code a reader of any stack can follow.

## Where things go

- `kc-dev` holds everything about software development: a skill per job, the coding rules as pages, two reviewers. `kc-status-bar` is a separate extra.
- Name a skill after the job, the way a person would ask for it. A skill may name another `kc-dev` skill for a step; what it names exists (`plugins/kc-dev/tests/links.test.sh`).
- A rule about writing code goes on the page in `plugins/kc-dev/rules/` for that kind of file. `plugins/kc-dev/tests/load-rules.test.sh` holds which files get which page.
- Any other rule goes in the skill whose description already covers it. One that would need the description changed belongs elsewhere, or in a new skill.
- The kit retired one word for a review checkpoint: `scripts/check-retired-words.sh` fails it in any tracked file. Say reviewer, check, guard or record.

## Plugins stand alone

- A plugin works in any repo that installs it, with nothing added to that repo.

- What a skill, agent, hook or script runs ships inside the plugin.
- A file it reads from the repo is optional configuration with a default that works when the file is missing.
- A project's own rules live in that project's plugin or repo, never here.

- Before a plugin change calls, sources or requires anything outside its own folder, ship it in the plugin or make it optional config. Examples: a hook that ran a check script only when the repo had one at a fixed path; a skill whose steps call a `make lint` target few repos have; an agent told to read a docs folder by a path one project uses.

## Lessons

- A lesson comes from the maintainer's other work: a correction, a review comment or a QA finding that a habit would have caught (`kc-dev:write-lessons`). What a review finds on a kit PR is fixed in that PR or left open, never the reason for the next one. Each batch of lessons is its own PR, merged once its checks pass.

- Installs update only with auto-update on for this marketplace. Where `DISABLE_AUTOUPDATER=1` is set (desktop app sessions have been seen with it), `FORCE_AUTOUPDATE_PLUGINS=1` in `~/.claude/settings.json` is also needed: a key under `env`, set to the text `"1"`. When a lesson does not show up, check `claude plugin list` before assuming it loaded.

- Before writing a lesson:

1. Write the class of mistake in one sentence, then two or three other cases it would catch, from other areas. The case that taught it is one example among those.
2. Treat wording the request suggests (from the user or another session) as a starting point. It was written about the case.
3. Place it at the first layer that can hold it: a check (lint rule, type, test or script) whose error says what to do, a hook at the moment of action, a rules page, a skill. Prose alone, with nothing a machine runs behind it, is not accepted.
   - Text in every session is only for a short must. `scripts/check-always-on.sh` measures it, and raising or removing a budget flag in `ci.yml` needs a `budget-raised: <why>` line in the description (`scripts/check-budget-change.sh`).
   - A change that adds a kind of token cost the script cannot see extends the script in the same PR.
4. Prove it: the check fails on the old mistake and stays quiet on correct code.
   - A skill, reference, agent or rules page that grows needs a line `held-by: <path>` in the description for each test or eval file that holds the new text. The change adds lines to that file (`scripts/check-lesson-proof.sh`). A reword or a removal needs nothing.
   - What only a model can show gets an eval case under the plugin's `evals/`, with realistic files from a neutral domain and one grader per thing it must do.
   - Run every case the change adds or changes with `bash scripts/run-changed-evals.sh main` once the change is committed, on your own login. A case passes when it passes every grader with the kit and fails every scored grader without it (a case tagged `negative` needs only the first).
   - When the change also edits a rule in a plugin the case loads, the case runs a third time with those edits taken out and must fail there. A case that only holds existing behaviour is tagged `guard` and skips that run.
   - Commit the case's `proof.json`. CI runs no model and holds no key: it fails a changed case with no record, a failed run, or a run made from other files, so an edit after the run means running it again.
5. Grade the draft against `.claude/hand-off-checklist.md`. The PR description states the class and the other cases.

## Versions

- Raise a changed plugin's `plugin.json` version by the smallest step that fits. Semver's "new behavior is a minor" does not apply: a new rule is the everyday change, and a minor for each says more changed than did.

- **Patch:** a rule, box, example or wording added to or changed in an existing skill, agent or script, and any fix. Almost every PR, every lesson included.
- **Minor:** a new skill, agent, hook or command in the plugin.
- **Major:** renaming or removing something an install relies on (a plugin, skill, agent or installed rule file), so users must reinstall or rerun something.

- When unsure, it is a patch; ask before going higher. `CHANGELOG.md` gets one line per plugin version, newest first.

## Before a PR

- [ ] Run `kc-dev:finish`. It reviews the change once and follows `.claude/hand-off-checklist.md`, which checks the rules above and the version bump.

## Developing

- Layout, conventions and release steps are in `docs/architecture.md`. The README stays short and is for someone who has never seen the kit: what to install, what to say, what happens. A new `kc-dev` skill gets its line there. Detail goes in `docs/architecture.md`.

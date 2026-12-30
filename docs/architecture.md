# Architecture

- How the kit is laid out and why. A decision cites the Claude Code documentation it rests on, or a measurement taken in this repo when the documentation was silent.

## Layout

```
kc-claude-kit/
├── .claude-plugin/marketplace.json      # plugin entries carry no "version"
├── .github/workflows/ci.yml             # validate, lint, script and plugin tests, eval records
├── .claude/hand-off-checklist.md        # what a pull request here must have
├── scripts/                             # CI checks and their tests
├── docs/architecture.md                 # this file
├── CHANGELOG.md
└── plugins/
    ├── kc-dev/                             # software development
    │   ├── rules/<page>.md                 # coding rules, a page per kind of file; the frontmatter says which files
    │   ├── skills/<job>/                   # one skill per job, with its own scripts and references beside it
    │   ├── skills/review/scans/<topic>/    # scripts that list lines worth a look; gather.sh runs them all for a review
    │   ├── skills/optimize/references/     # one worked example per kind of slow thing, read only for that kind
    │   ├── agents/                         # reviewer (bugs, rules) and skeptic (should this exist?)
    │   ├── hooks/load-rules.sh             # gives Claude a page when it opens or changes a matching file
    │   ├── hooks/remind-to-watch.sh        # the command that watches a pull request opened or commented on; after a merge, the check in production
    │   ├── hooks/guard-commands.sh         # the only blocks: a merge, a post on someone else's pull request, a pull request not reviewed and tried, a private name in a public repo
    │   ├── scripts/default-branch.sh       # the branch a change is compared with; the review and clean-up use it
    │   ├── scripts/pages-for.sh            # which pages a file gets; the hook and the review both ask it
    │   ├── evals/                          # cases run with and without the plugin
    │   └── tests/
    └── kc-status-bar/                      # a mod that draws pills above the prompt
```

- Skills and agents are written `kc-dev:<name>`: `kc-dev:review`, `kc-dev:skeptic`.

## Decisions

### Coding rules load from a hook, not from a skill

- A rule helps only when it is read before the code is written. In 28 days of sessions, rules kept as skills were loaded 1,595 times by reviewers and 74 times by main sessions, so most arrived at the review.
- `kc-dev` keeps rules as pages, and a PostToolUse hook adds the matching pages to Claude's context when it opens or changes a file. Measured on 2.1.356: the text of a skill with `paths:` was not in context after reading a matching file (0 of 2 runs); text added by a plugin's hook was (2 of 2).
- Nothing is copied to the user's machine and nothing loads at session start. Each page is given once per session and agent, and again after a compaction. One call's text stays under the 10,000 characters Claude Code passes on ([hooks](https://code.claude.com/docs/en/hooks)); `load-rules.test.sh` holds that and the size of the page every code file gets.

### Few blocks, and only on the action

- Instructions are context; a PreToolUse hook is what blocks an action ([memory](https://code.claude.com/docs/en/memory), [hooks](https://code.claude.com/docs/en/hooks)). `guard-commands.sh` blocks the three things that cannot be taken back, and a pull request with a skipped review or try-out.
- A Stop or SubagentStop hook runs after the person has read the reply, so a reminder or block there never improves the work. `scripts/check-stop-hooks.sh` allows none.

### Deterministic work is scripts

- "Prefer scripts for deterministic operations", and for a script that is executed "only the script's output consumes tokens" ([skill best practices](https://platform.claude.com/docs/en/agents-and-tools/agent-skills/best-practices)). The review's scans are scripts with fixture tests, so a broken pattern fails CI instead of passing a review.
- A scan lists every candidate, loose matches included, and the reviewer judges each. A shape left out to keep a scan quiet never reaches the reviewer; a hit the reviewer dismisses costs one line.

### Files a repo can add

| File | What it does |
|---|---|
| `.claude/hand-off-checklist.md` | Lists what a pull request must have before review |

### Versioning

- `version` lives in each `plugin.json` only; setting it in the marketplace entry too is masked by `plugin.json` without warning ([marketplaces](https://code.claude.com/docs/en/plugin-marketplaces)). Releases are tagged `{plugin}--v{version}` with `claude plugin tag`.

### Tests

- `claude plugin validate --strict` and the script tests run on every PR. `claude plugin eval` suites live in a plugin's `evals/` and run each case with and without the plugin ([plugin evals](https://code.claude.com/docs/en/plugin-evals)). They cost model calls, so they run locally on your own login, and CI runs no model: it checks the `proof.json` each changed case commits (`scripts/run-changed-evals.sh`).

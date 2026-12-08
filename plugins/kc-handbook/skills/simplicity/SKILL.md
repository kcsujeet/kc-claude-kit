---
name: simplicity
description: "DRY, YAGNI and KISS conventions: reuse before writing, delete what adds nothing, narrow types, one-caller props, familiar user flows. Use when writing or reviewing code that adds a helper, component, type, prop or abstraction, repeats logic, or changes a flow (sign-up, checkout)."
user-invocable: false
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,rb,py,swift,go,java,kt,php,cs,rs}"
---

# Simplicity

## Contents

- Review checklist
- Sweeps

## Review checklist

- [ ] Tick every box for each construct you add or change. Report each: PASS, FAIL (file:line) or N/A (why).

- [ ] §P1 DRY: no knowledge duplicated that should have one source (logic, constant, helper, setup, comment, near-copied file), tests included: `near-copies.sh`, `repeated-lines.sh`, `repeated-literals.sh`.
- [ ] §P2 YAGNI: no unused params or props, no single-caller abstraction built for a hypothetical second, no config option nothing passes (`unused-options.sh`), no dead branch.
- [ ] §P3 KISS: no materially simpler equivalent left: a lookup object beats nested conditionals, an early return beats nesting, an existing util or stdlib call beats a hand-roll.
- [ ] §P4 Before writing it, each new helper, check, type, state, text or library import was searched for in the libraries and components in use and repo-wide (`existing-matches.sh`, `same-field-types.sh`, `wrapped-imports.sh`), a verdict per candidate.
- [ ] §P5 Numeric coercions are NaN-safe and keep a legitimate `0` (no bare `value ?? 0`, `Number(x) || 0`); a conversion repeated at 2+ sites is a named helper.
- [ ] §P6 Every new construct (variable, branch, guard, helper, prop, option, type, wrapper) survives "what breaks if I delete or collapse this?"; give the simpler form; named intermediates exempt.
- [ ] §P7 Return and param types are as narrow as their sink: no `| undefined`, `| null` or `| ''` member the consumer treats like the default; the sink's behaviour was opened or run first.
- [ ] §P8 Where the PR or review says a new member mirrors an existing sibling, the two signatures sit side by side in the evidence; an unjustified difference is a finding.
- [ ] §P9 No refactor leftovers: no duplicated markup or block, unused import, prop or param never read, or commented-out code. (N/A: none in the diff)
- [ ] §P10 A prop or option added to a shared component or helper for one caller's case is questioned: could the caller own it or compose the shared piece? (N/A: no shared signature changed)
- [ ] §P11 A new helper carries knowledge its callers should not hold (API call, format, rule, several steps); a wrapper around one plain expression, checks joined by and/or included, FAILS at any caller count.
- [ ] §P12 Defaults carry the everyday case: no new variant per scenario of a component, hook, util or fixture when the base unit could take a default and the differing caller passes an override.
- [ ] §P13 Every new or reshaped unit matches ~10 similar pieces read; where the repo does the job more than one way, `construct-variants.sh` counts each and the person is asked, never a silent pick.
- [ ] §P14 Every new branch, fallback or exception for a data state (blank, missing, legacy) cites the writer or query showing it can still occur; a state defaults or a backfill rule out FAILS.
- [ ] §P15 Deferred work is done when its condition is met: grep the markers of the work this diff finishes (`once`, `after`, `remove when`); each met condition FAILS unless the code is removed.
- [ ] §P16 The whole change is the simplest shape that works: state the goal, compare one other way; two mechanisms for one job or a redundant layer FAILS when the other is materially simpler.
- [ ] §P17 Familiar flows (sign-up, sign-in, reset, checkout, settings) keep the order and behaviour people know; a dropped, merged or added step FAILS unless the diff says why; enumerate each flow.
- [ ] §P19 New code has precedent: each `no-precedent.sh` hit (a package, CSS property, global or config pattern no other code uses) FAILS unless the repo's way is used or a comment says why.
- [ ] §P18 A value a shared unit derives by convention (a name from a name, a default from a pattern) is not made cleverer for one caller; that caller passes an optional override.

- Examples and edge cases per box: references/detail.md (read when a box is unclear).

## Sweeps

- [ ] Save the diff under review to a file and run the script over it; `-` reads the diff from stdin. Each hit gets its own verdict.

- `near-copies.sh` (§P1): each added file that shares at least half its code shape with another file of the repo, tests included; give each pair a verdict (consolidate, or why both stay). Receipt: `checked near copies: N hits`.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/near-copies.sh" <diff-file> <repo-root>
  ```

- `existing-matches.sh` (§P4): each new top-level helper or constant whose name shares two content words with one already in the repo, each field compared with a literal or enum member the repo already compares, and each regex the repo already holds; give each a verdict (reuse it, or why the new one differs). Receipt: `grepped existing matches: N hits`.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/existing-matches.sh" <diff-file> <repo-root>
  ```

- `same-field-types.sh` (§P4): each type or interface the diff adds whose fields are mostly those of a type the repo already has, read from the repo's tracked files; give each a verdict (reuse or derive from it, or why the new one differs). Receipt: `checked same field types: N hits`.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/same-field-types.sh" <diff-file> <repo-root>
  ```

- `wrapped-imports.sh` (§P4): each name the diff imports straight from a library that the repo reaches through a module of its own (one other files import, named for the name or one of its few direct importers; type-only and workspace imports skipped); give each a verdict (use the wrapper, or why the raw import is needed). Receipt: `checked wrapped imports: N hits`.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/wrapped-imports.sh" <diff-file> <repo-root>
  ```

- `unused-options.sh` (§P2): each optional prop, option or field the diff declares that nothing passes: for a `<X>Props` member, no `<X>` tag sets it (a spread is named in the hit); otherwise no `name=` or `name:` anywhere; give each a verdict (drop it, or name the caller). Receipt: `checked unused options: N hits`.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/unused-options.sh" <diff-file> <repo-root>
  ```

- `repeated-lines.sh` (§P1): the same statement or comment added 3+ times across the diff, or twice in test files (a store reset, a mock setup, one reason commented on every unit). Receipt: `grepped repeated lines: N hits`.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/repeated-lines.sh" <diff-file>
  ```

- `repeated-literals.sh` (§P1): each long quoted string an added line writes that another file already holds; reference the source's name, or keep it with a reason. Receipt: `grepped repeated literals: N hits`, with a verdict per hit (the verification record recounts it).

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/repeated-literals.sh" <diff-file> <repo-root>
  ```

- `construct-variants.sh` (§P13), a lookup: one `<label>=<regex>` per way the repo might write the job; it prints the file count of each and `verdict: follow` or `verdict: ask`. On ask, recommend one with the counts and ask before writing it.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/construct-variants.sh" --in <path> '<label>=<regex>' '<label>=<regex>'
  ```

- `no-precedent.sh` (§P19): tokens the added lines introduce with zero uses in the repo at the base. Receipt: `grepped no precedent: N hits`.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/simplicity/scripts/no-precedent.sh" <diff-file> <repo-root>
  ```

- `added-lines.sh` (citation map): every added line as `path:line: text`, with the source line number at the head SHA. Cite every finding's line from this output or from a sweep hit, never from a position in the diff file.

  ```bash
  bash "${CLAUDE_PLUGIN_ROOT}/scripts/added-lines.sh" <diff-file>
  ```

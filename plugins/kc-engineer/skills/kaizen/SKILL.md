---
name: kaizen
description: "Before handing over work that works: measure it, find a better way, leave what you touched better, apply it or note tries."
---

# Kaizen

Leave each place better than you found it. Working is the floor, not the finish, for your own work and for the code it touched: a component, function or file the change edits ends no bigger or more tangled for one caller, and the mess beside the change is tidied. `kc-handbook:simplicity`, `kc-handbook:performance`, `kc-process:delegate` and `kc-engineer:investigate` are how. Cases: `references/detail.md`.

## Steps

1. Measure what you just did: time, runs, steps, size, lines, cost. A number from a run, not an estimate. Nothing to measure yet means measure it first.
2. Assume a better way exists. List two or three alternatives, the ones that do less first: delete a step, a loop or a branch; reuse what exists; only then add something.
3. Try the most promising and measure again the same way.
4. Apply it or record what was tried. Keep it only when it is better on the measure and no worse on clarity, correctness and simplicity. A gain that adds code, a cache, a flag or a special case names its cost and goes through the same gates.
5. Leave every touched unit better. Run `unit-surface-growth.sh` on the diff: each existing type or function that grew gets a verdict, its own job or reshape it (the caller passes an override, the state moves to its owner). In each file you edited, delete dead code and trim repetition near the change, and list what you trimmed.
6. Keep it out of the reply: nothing about this check goes to the person. When nothing better exists, move on.

- Faster or cheaper and simpler go together; a speedup that makes the code harder to read or trust is a trade, and a trade is the person's call.

## Sweep

- `unit-surface-growth.sh` (§KZ6): a member added to an existing props or options type, or a parameter added to an existing function; new files are left out. Receipt: `grepped unit surface growth: N hits`, one verdict per hit.

  `~bash
  bash "${CLAUDE_PLUGIN_ROOT}/skills/kaizen/scripts/unit-surface-growth.sh" <diff-file> [repo-root]
  `~

## Gate checklist

- [ ] §KZ1 Measured with a number from a run, not an estimate.
- [ ] §KZ2 Two or three alternatives were listed, the ones that do less first.
- [ ] §KZ3 The most promising was tried and measured the same way.
- [ ] §KZ4 Kept only when better on the measure and no worse on clarity, correctness and simplicity; a gain that costs says what and passed the same gates.
- [ ] §KZ5 Nothing about this check went into the reply to the person.
- [ ] §KZ6 Every existing unit that grew got a verdict (its own job, or reshaped); grepped unit surface growth: N hits, one verdict each.
- [ ] §KZ7 Each edited file was left tidier: dead code deleted and repetition trimmed near the change, listed per file.

# kc-engineer:kaizen detail

### Full wording before the steps rewrite

- The whole `SKILL.md` body as it was, moved verbatim (headings two levels down). Read the part a step or box points to.

### Kaizen

- Leave each place better than you found it: your own work and every existing unit it touched. Working is the floor, not the finish. This is when to look for better and whether to take it; `kc-handbook:simplicity`, `kc-handbook:performance`, `kc-process:delegate` and `kc-engineer:investigate` are how, and are not repeated here.

#### Procedure

1. **Measure what you just did:** time, runs, steps, size, lines, cost. A number, from a run, not an estimate. Nothing to measure yet means measure it first.
2. **Assume a better way exists.** List two or three alternatives, the ones that do less first: delete a step, a loop or a branch; reuse what exists (`kc-handbook:simplicity`); then, only then, add something.
3. **Try the most promising, measure again** the same way.
4. **Apply it or record what was tried.** Keep it only when it is better on the measure and no worse on clarity, correctness and simplicity. A gain that adds code, a cache, a flag or a special case names what it costs and goes through the same topics as any change.
5. **Leave every touched unit better.** Run `unit-surface-growth.sh` on the diff: a member added to an existing props or options type, or a parameter added to an existing function, gets a verdict, the unit's own job or reshape it (the caller passes an override, the state moves to the component that owns its readers). In each file you edited, delete dead code and trim repetition near the change, and list what you trimmed per file.
6. **Keep it out of the reply.** Nothing is written to a file and nothing about this check goes to the person. When nothing better exists, move on: "tried a cache (40 s to 38 s, +30 lines) and a batch query (changes the order)" is noted in your own reasoning, not a deliverable.

- Faster or cheaper and simpler go together: prefer the change that deletes code, removes a step or a moving part. A speedup that makes the code harder to read or to trust is a trade, and a trade is the person's call.

#### Cases

- A test suite accepted at 9 minutes because it passes: measure where the time goes, drop the setup repeated per case.
- A review that re-reads every file when the changes since the last round would do.
- A query fine on today's data: run it on ten times the rows before calling it done.
- A request to raise a limit or add a workaround, made before measuring one's own part in it.
- A shared button that took one more flag for one screen's case, passed down through four components, when the button could take an override and the screen could own the state.
- A spec file whose new cases were tidy while the old ones beside them repeated the same request five times.
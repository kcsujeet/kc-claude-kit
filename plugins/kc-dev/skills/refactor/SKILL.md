---
name: refactor
description: "Rebuilds code that has become hard to change, so it is simpler, easier to use and stronger: anything from one function to a feature or the whole project. Use on \"refactor this\", \"simplify this\", \"clean up this code\", \"rewrite this\", \"this is too complicated\", \"it keeps breaking\"."
---

# Refactor something

The new version is better in every way, or it does not replace the old one. Worse in one respect is a bug to fix, not a trade to accept.

## Steps

1. **Find out why it is hard.** Read the code, every past fix to it and its tickets, open ones too. Look for the one cause behind several of them.
   - `bash "${CLAUDE_PLUGIN_ROOT}/skills/plan/scripts/list-past-tries.sh"` lists every related pull request, dropped ones first. Give it the files and topic words, for each repo involved. Read commits and comments too, since a description can be empty.
   - Write down each approach, why it was dropped, and what you did not read. No reason written: ask the person before you propose it again, and note their answer as theirs.
2. **Agree what better means.** Write down each goal in the person's words. Each is ticked, or named as not done, before hand-over.
   - Write down what must never change too, how it looks included. An option that breaks one of these is out, not a cost to weigh.
3. **List everyone who uses it**, by search, and what each relies on: values, the order of events, defaults nobody set, the odd case an old fix was for.
   - List what today's code protects against: retries, timeouts, fallbacks, order, size limits, work in the background. Say for each how the new one keeps it, or why it can go.
4. **Design from the caller's side.** Write the calls first.
   - One way to do each thing. No two names that are easy to mix up. Types a reader takes in at a glance.
   - Only what someone uses today, unless the person says more is coming.
   - Before you propose it, see how others solve it and try the riskiest cases for real: refused, slow, missing, twice, changed halfway. End the proposal with `Tried:`, `Not tried:` and `Way back:`.
5. **Fix the cause.** Keep each fact in one place. Remove before you add.
6. **Keep what works.** Each past bug gets a test before the rewrite. Give old and new the same input everywhere it is used, and compare all that comes out: what people see down to an icon or a gap, answers to other systems, stored rows, messages sent.
   - Measure, do not look: `kc-dev:test` has a script that compares two versions of a screen. Compare with the neighbours too.
   - The old one is a checklist, not the goal. For each difference ask which one is better for the person using it. Bring back what was lost, leave its faults behind, and fix a fault both have in the new one.
7. **Try to break it**, as below.
8. **Make the report**: `references/report.md`.
9. **Roll it out so it can be taken back**, as below.
10. **Look again.** Read the result as someone new and simplify what you can. Then delete the old version and everything only it needed.

## Rolling it out

- A small change nobody would notice needs one pull request and no switch. For the rest:
- **Behind a switch:** a flag, a setting, whatever the project has. Off is exactly the old behaviour. On for a few first, then for more; turning it off is the way back, with no release.
- What sits outside the switch cannot be turned off, such as a fix for everyone or a shared type. Keep it small and name it.
- **In several pull requests**, each safe to merge and to take back alone, and saying how: what reaches everyone, the new version unused, the switch, later the removal of the old one.

## The bigger it is

- **A feature:** follow it from end to end first: screen, server, job, stored data, message. Then move one path at a time, each working and shippable alone.
- **The whole project:** agree the target shape on one page, and take one part all the way through to prove it.
  - Add a check that refuses new code in the old way, and count what is left after each step.
  - Do the repeated part with a script. Finish it: two ways side by side for good is worse than the old one.
- **Stored data or an API others call:** old and new both work during the move. Copy, compare, switch, and only then remove.
- **Only moving or renaming:** nothing else changes in that step. Behaviour changes and new features go in a change of their own.

## Try to break it

- **Input:** empty, missing, zero, very long, repeated, wrong type, odd characters, a deleted record.
- **Every step on the way:** look after each key, click and tick. "21" passes through "2".
- **The way there:** the same step by mouse, by keyboard, from a shortcut and right after another step; the same call after a success and after a failure.
- **Time:** act before the answer comes, twice in a row, while it is saving, after leaving. Answers that arrive late, in the wrong order, or never.
- **Order:** thousands of random sequences with a rule that must always hold. What was entered, shown and sent are the same: comparing only two misses input that was thrown away.
- **Size:** nothing, one, and far more than anyone has. Compare speed and memory with the old version.
- **Combinations:** the pairs of options real callers use together.
- **People:** keyboard only, a screen reader, a phone, another language, another role.
- **Failure:** the network, the server and the other system each fail halfway.

- Each break becomes a test. Name its kind and search for that kind everywhere at once.
- "Known gap, same as today" is a fault to fix or to ask about, not to note.
- After a round that found something, go again in a different way, until a round finds nothing. Say what could not be tried.

## Ready to replace the old one

- [ ] Every goal is ticked or named as not done, and nothing that must never change has changed.
- [ ] Every user of it was measured, old against new, in every state. Until then it is not called tested.
- [ ] It is not worse in anything: behaviour, speed, size, accessibility, error messages, ease of use.
- [ ] It has fewer parts, or the reason it has more is written down.
- [ ] The report matches the final code.

- `references/shared-field.md` tells one refactor from start to finish.

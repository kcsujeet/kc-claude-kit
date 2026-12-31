---
name: refactor
description: "Rebuilds code that has become hard to change, so it is simpler, easier to use and stronger: anything from one function to a feature or the whole project. Use on \"refactor this\", \"simplify this\", \"clean up this code\", \"rewrite this\", \"this is too complicated\", \"it keeps breaking\"."
---

# Refactor something

The new version is better in every way, or it does not replace the old one. Worse in one respect is a bug to fix, not a trade to accept.

## Steps

1. **Find out why it is hard.** Read the code, every past fix to it (`git log --follow -p <file>`, the pull requests and their tickets) and the tickets still open. Look for the one cause behind several of them.
   - Find what was tried and dropped: `bash "${CLAUDE_PLUGIN_ROOT}/skills/plan/scripts/list-past-tries.sh" --search "<its name>" <files>`. `git log` shows merged work only. Read those pull requests commit by commit, also when the description is empty.
   - Write down each approach, when it was dropped and why. No reason written anywhere: ask the person before you propose it again.
2. **Agree what better means.** Write down each goal the person names, in their words, and add to the list when they name another. Each is ticked, or named as not done, before hand-over.
   - Write down what must never change too, how it looks included. An option that breaks one of these is out. It is not a cost to weigh.
3. **List everyone who uses it**, by search and not from memory, and what each relies on: the values, the order of events, the odd case an old fix was for.
4. **Design from the caller's side.** Write the calls first.
   - One way to do each thing. No two names that are easy to mix up.
   - Types a reader takes in at a glance. The caller gets back what it needs without looking it up again.
   - Only what someone uses today, unless the person says more is coming.
   - Before you propose it: hold it against what was dropped, see how others solve the same thing, and try it on one real case. Say what you tried and what you only read.
5. **Fix the cause.** Keep each fact in one place. Remove before you add.
6. **Keep what works.** Each past bug and each behaviour an old fix put there gets a test before the rewrite. Run old and new side by side with the same input, everywhere it is used, and explain each difference: a bug fixed, or a bug made. Compare all that comes out, part by part: what people see down to an icon or a gap, answers to other systems, stored rows, messages sent.
   - The old one is a checklist, not the goal. Comparing shows what got lost or broken. For each difference ask which one is better for the person using it: bring back what the old one did well, and leave its faults behind.
   - Alike is not yet right. Judge each thing both do as if it were new, and fix a fault they share in the new one.
   - Measure, do not look: `kc-dev:test` has a script that does the same steps on both versions of a screen and prints each difference. Looking at the new one alone shows what it does, never what it lost.
   - Look for what the old one did unasked: a default its callers never set, such as a width, an icon, a limit or an order.
   - Compare it with its neighbours too. A part can match the old one and still stand out beside the others.
7. **Try to break it.** See below. Leave nothing untried that you can think of.
8. **Make the report.** Every refactor gets one: `references/report.md`.
9. **Switch over in small steps** that can each be undone, with the old version kept until the new one has proven itself. See Rolling it out.
10. **Look again.** Read the result as someone new, find what can still be simpler, and do it. Then delete the old version and everything only it needed.

## Rolling it out

- **Behind a switch**, unless the change is small or nobody would notice a fault in it. Then say why there is none. Use what the project has: a flag, a setting, a second address.
  - Off is exactly the old behaviour. On for a few first, then for more. Turning it off is the quick way back, with no release.
  - What sits outside the switch, such as a fix for everyone or a shared type, cannot be turned off. Keep it small and name it in the pull request.
- **In several pull requests**, each safe to merge and to take back alone: what reaches everyone, the new version unused, the switch, and later the removal of the old one. Each says how to undo it.

## The bigger it is

- The steps above hold for one function, a feature or a whole project. These come on top.
- **A feature:** follow it from end to end first: screen, server, job, stored data, message. Say which part owns each fact, then move one path at a time, each working and shippable alone.
- **The whole project:** put the target shape on one page and agree it. Take one part all the way through to prove it, before the rest follows.
  - Add a check that refuses new code in the old way, and count what is left after each step.
  - Do the repeated part with a script, and read what it changed.
  - Finish it. Two ways side by side for good is worse than the old one.
- **Stored data or an API others call:** old and new both work during the move. Copy, compare, switch, and only then remove, with a way back at each step.
- **Only moving or renaming:** nothing else changes in that step, so a difference is always a mistake.
- Behaviour changes and new features wait, or go in a change of their own.

## Try to break it

- Do each of these to the old and the new version. The new one is at least as good every time.

- **Input:** empty, missing, zero, very long, repeated, wrong type, odd characters, a record with a field left out, one that was deleted.
- **Every step on the way:** look after each key, click and tick, not only at the end. "21" passes through "2".
- **Time:** act before the answer comes, go to something else straight after typing, twice in a row, while it is saving, after leaving. Answers that arrive late, in the wrong order, or never.
- **Order:** every action first, last and undone. Then thousands of random sequences, with a rule that must always hold, such as "nothing changes unless the user acts". What was entered, what is shown and what is sent are all three the same: comparing only two of them misses input that was thrown away.
- **Size:** nothing, one, and far more than anyone has. Compare speed and memory with the old version.
- **Combinations:** the pairs of options real callers use together. A bug often sits between two options that each work alone.
- **People:** keyboard only, a screen reader, a phone, another language, another role.
- **Failure:** the network, the server and the other system each fail halfway.

- Each break found becomes a test. Name its kind and search for that kind everywhere at once: a wrong pointer means every look under the pointer is checked, on every part, not that one alone.
- "Known gap, same as today" is a fault to fix or to ask about, not a note for the pull request.
- Something awkward to use that you notice in the new version is fixed, not reported and left.
- A round that finds something is followed by another, done in a different way, without being asked. Stop when a whole round finds nothing new, and say what could not be tried.

## Ready to replace the old one

- [ ] Every goal is ticked or named as not done.
- [ ] Every user of it was measured, old against new, in every state, and each difference is explained by which one is better for the person using it. Until then it is not called reviewed or tested.
- [ ] No fault of the old one came along because both had it.
- [ ] It is not worse in anything: behaviour, speed, size, accessibility, error messages, ease of use.
- [ ] It has fewer parts, or the reason it has more is written down.
- [ ] What was tried and dropped before is listed with its reason, and this is none of it.
- [ ] The design passes every rule of what must never change, and was tried on a real case before it was proposed.
- [ ] The report exists, matches the final code, and is linked on the first line of each pull request and on the ticket.
- [ ] It can be turned off without a release, or the reason it cannot is written down. Old and new were both tried through the switch.
- [ ] Each pull request can be taken back alone, and says how.

## Examples

- Read `references/shared-field.md` for one refactor told from start to finish. It is a shared component; the way of working is the same for anything else.

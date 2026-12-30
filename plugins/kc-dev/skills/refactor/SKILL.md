---
name: refactor
description: "Rebuilds code that has become hard to change, so it is simpler, easier to use and stronger than before: a component, a class, a module, an API. Use on \"refactor this\", \"simplify this\", \"clean up this code\", \"rewrite this\", \"this is too complicated\", \"it keeps breaking\"."
---

# Refactor something

The new version is better in every way, or it does not replace the old one. Worse in one respect is a bug to fix, not a trade to accept.

## Steps

1. **Find out why it is hard.** Read the code, every past fix to it (`git log --follow -p <file>`, the pull requests and their tickets) and the tickets still open. Look for the one cause behind several of them.
2. **Agree what better means.** Write down each goal the person names, in their words, and add to the list when they name another. Each is ticked, or named as not done, before hand-over.
3. **List everyone who uses it**, by search and not from memory, and what each relies on: the values, the order of events, the odd case an old fix was for.
4. **Design from the caller's side.** Write the calls first.
   - One way to do each thing. No two names that are easy to mix up.
   - Types a reader takes in at a glance. The caller gets back what it needs without looking it up again.
   - Only what someone uses today, unless the person says more is coming.
5. **Fix the cause.** Keep each fact in one place. Remove before you add.
6. **Keep what works.** Each past bug and each behaviour an old fix put there gets a test before the rewrite. Run old and new side by side with the same input, everywhere it is used, and explain each difference: a bug fixed, or a bug made. Compare what people see too, part by part: an icon, a gap, a placeholder.
7. **Try to break it.** See below. Leave nothing untried that you can think of.
8. **Switch over in small steps** that can each be undone, with the old version kept until the new one has proven itself.
9. **Look again.** Read the result as someone new, find what can still be simpler, and do it. Then delete the old version and everything only it needed.

## Try to break it

- Do each of these to the old and the new version. The new one is at least as good every time.

- **Input:** empty, missing, zero, very long, repeated, wrong type, odd characters, a record with a field left out, one that was deleted.
- **Time:** act before the answer comes, twice in a row, while it is saving, after leaving. Answers that arrive late, in the wrong order, or never.
- **Order:** every action first, last and undone. Then thousands of random sequences, with a rule that must always hold, such as "nothing changes unless the user acts".
- **Size:** nothing, one, and far more than anyone has. Compare speed and memory with the old version.
- **Combinations:** the pairs of options real callers use together. A bug often sits between two options that each work alone.
- **People:** keyboard only, a screen reader, a phone, another language, another role.
- **Failure:** the network, the server and the other system each fail halfway.

- Each break found becomes a test, and you look for the same mistake elsewhere.
- Something awkward to use that you notice in the new version is fixed, not reported and left.
- Stop when a whole round finds nothing new, and say what could not be tried.

## Ready to replace the old one

- [ ] Every goal is ticked or named as not done.
- [ ] Every user of it was compared, old against new, and each difference is explained.
- [ ] It is not worse in anything: behaviour, speed, size, accessibility, error messages, ease of use.
- [ ] It has fewer parts, or the reason it has more is written down.
- [ ] The person can see the proof: what was compared, what was fixed, what was not reached.

## Examples

- Read `references/shared-field.md` before you refactor a shared component.

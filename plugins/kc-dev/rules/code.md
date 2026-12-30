---
paths:
  - "**/*.{ts,tsx,js,jsx,mjs,cjs,vue,svelte,rb,rake,py,go,swift,kt,java,php,cs,rs,sh}"
---
# Any code

- Read two or three files that do a similar job first, and do it their way: layers, names, file places.
- Look for an existing helper, component or library call before writing one.
- Write the simplest thing that does the job. Add and keep nothing that nothing uses: a parameter, option, branch, function, method, class, constant, type, export, route, column, setting, translation, test helper, import or commented-out code. Keeping one for later needs the person's word.
- A one-line expression stays inline; a helper that only passes a call on goes.
- Say each piece of knowledge once: the same logic, constant or markup in two places becomes one.
- Give a function one job. A reader does not save, format and send as well.
- Put code beside its only user, helpers, types and constants included, in a file named after it (`OrderForm.utils.ts`). A file's name says what is in it: `OrderForm.tsx` declares `OrderForm`. When a second real user appears, lift it to the nearest folder that holds all its users and no higher, and lift it again for one further away. Shared code never imports from a feature.
- Name a shared file by its subject (`orders.utils.ts`) and split it by a smaller one when it grows (`orderHeader.utils.ts`). Add a helper to the file that covers its subject: never a file for each, never a catch-all like `orderHelpers.ts`.
- Imports flow one way. A file uses its own parts, or what sits in a folder above it. Needing another unit's own helpers, types or constants is the sign to lift them.
- Names say the role, not the type: no `data`, `result`, `temp` or `item`. Functions start with a verb and name their effect; booleans read as a statement (`isOverdue`).
- Use the word the codebase already uses for a thing. When a thing changes meaning, rename everything still describing the old one.
- Return early instead of nesting. Use a lookup object instead of a long `switch` or `else if`. No nested or multi-line ternaries.
- Name the parts of a long condition or a dense expression before using them.
- Name a number that carries a decision (a limit, a timeout) and say why it has that value.
- Comment only what the code cannot say: a constraint, an order that matters, a reason. Never narrate the change.
- Handle empty, null, zero and the first-ever case. Keep a real `0`; do not replace it with a default.
- Add no branch for a state that nothing can produce any more.
- Before changing a function, field or default, find every use and check each still works. A sibling path with the same rule gets the same change.
- Fixing a bug: search for the same mistake elsewhere and fix it or say why it is safe.
- A count uses the same filter as the list it counts.
- Re-check shared state under the lock or transaction that writes it, above all after a slow call.
- Never swallow an error: handle it or let it rise. A message says what failed and what to do next.
- Never edit a generated file; change its source and run the generator.

---
name: plan
description: "Works out what to change and how before any code, compares it with a simpler way, and asks for one yes. Use on \"plan this\", \"how should we build this?\", or before code that stores something new, adds a part or moves behaviour."
---

# Plan a change

## Steps

1. Check the work is free: the ticket's assignee, and open pull requests that touch the same files (`gh pr list --limit 100 --json number,title,author,files`). If someone has it, say so and stop.
2. Read the request and everything it links to, designs and recordings included.
3. Look for what already does the job: in the codebase, its libraries and the framework. Search by the job, not by a name you expect.
   - Look for what was tried and dropped too: `bash "${CLAUDE_PLUGIN_ROOT}/skills/plan/scripts/list-past-tries.sh" --search "<topic>" <files>`, for each repo involved. Do not propose a dropped approach again before you know why it was dropped.
4. Read the code the change lands in, one level up included (the parent component, the calling service). Name who owns each piece of state or data.
5. Think of two ways to do it. Prefer the one with fewer parts and fewer places that know the same fact. Ask whether a smaller change would do.
   - First write what must never change, how it looks included. A way that breaks one of these is out.
6. List who else uses what you will change, and what each will see.
7. For stored data, say what happens to existing records and to callers still using the old form.
8. Say what today's code protects against (retries, timeouts, order, limits) and how the new one keeps it, how it can fail, and how anyone would notice.

## What to show

- Keep it to one screen: what changes for the user, the approach and why it beats the other one, what is left out, how it will be tested, how it is taken back, what you tried and what you did not, and the questions only the person can answer.
- For a screen, add a quick sketch or point to the design it follows.
- Wait for a yes. When the work turns out bigger than the plan, say so and ask again.

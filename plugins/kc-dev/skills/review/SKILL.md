---
name: review
description: "Reviews a change with separate reviewers and reports the problems in chat; fixes and posts nothing. Load it before reading the diff, small ones too: \"review this PR\", \"review my branch\", \"is this clean?\", \"good to merge?\", or a bare pull request link."
---

# Review a change

## Steps

1. Get the change into a folder outside the repo: `bash "${CLAUDE_PLUGIN_ROOT}/skills/review/scripts/gather.sh" <pr number | --branch [base]> --out <dir>`. It saves the diff, the file list and `scans.txt` (lines that often hold a problem), and prints the size and the rules pages that apply. When it prints a `checkout:`, that folder is the repo root for the review.
2. Read the title, the description and the linked issue. Say what the change is for in one line, and whether a simpler way would do the job.
3. Send the reviewers, all in one message, each with the folder, the repo root, the head commit and the rules pages printed:
   - `small`: one `kc-dev:reviewer` for bugs and rules.
   - `full`: `kc-dev:skeptic`, two `kc-dev:reviewer` for bugs (the same inputs, neither told of the other) and one for the rules.
4. Do not edit the repo while they read.
5. Check every finding yourself at the cited line. Drop one that does not hold, and say why. Reproduce a bug before calling it one.
6. For a change people can see or call, try it with `kc-dev:test`.
7. Report. Post nothing. Remove the checkout with the command that was printed.

## The report

```
### Review: <title>
**Verdict:** PASSED | FAILED (<n> findings) · **Head:** `<short sha>`

- 🔴 `<file>:<line>` <what goes wrong, and when>. <fix>.
- 🟠 ...

**Tried:** <what was run or opened, and what was seen>
**Simpler way:** <one line, or none found>
**Dropped:** `<file>:<line>` <finding>: <why it does not hold>
```

- 🔴 breaks something, 🟠 should be fixed, 🟡 small. Any 🔴 or 🟠 fails the review.
- One finding asks for the whole fix: name each place with the same problem.
- Say it when a problem was there before the change.
- To write the findings as pull request comments, load `kc-dev:comment-on-pr`.

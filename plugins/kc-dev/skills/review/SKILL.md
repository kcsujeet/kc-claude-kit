---
name: review
description: "Reviews a change with separate reviewers and reports the problems in chat; fixes and posts nothing. Load it before reading the diff, small ones too: \"review this PR\", \"review my branch\", \"is this clean?\", \"good to merge?\", or a bare pull request link."
---

# Review a change

## Steps

1. Get the change into a folder outside the repo: `bash "${CLAUDE_PLUGIN_ROOT}/skills/review/scripts/gather.sh" <pr number | --branch [base]> --out <dir>`. It saves the diff, the file list and `scans.txt` (numbered lines that often hold a problem), and prints the size and the rules pages that apply. When it prints a `checkout:`, that folder is the repo root for the review.
2. Read the title, the description and the linked issue. Say what the change is for in one line, and whether a simpler way would do the job.
3. Send the reviewers, all in one message, each with a name of its own (`bugs-1`), the folder, the repo root, the head commit and the rules pages printed:
   - `small`: one `kc-dev:reviewer` for bugs and rules.
   - `full`: `kc-dev:skeptic`, two `kc-dev:reviewer` for bugs (the same inputs, neither told of the other) and one for the rules.
   - Two pull requests are two reviews: each gets its own folder and its own reviewers.
4. Do not edit the repo while they read.
5. Check every finding yourself at the cited line. Set one aside only when you can show it is wrong. Reproduce a bug before calling it one.
6. For a change people can see or call, try it with `kc-dev:test`.
7. Write the report to a file, then run `bash "${CLAUDE_PLUGIN_ROOT}/skills/review/scripts/check-answers.sh" <dir> <report>`. It names each scan hit nobody answered or answered with an excuse, each finding left out or dropped without proof, and each other place its `Same:` searches find. Judge those at the line and run it again until it prints nothing; that records the review.
8. Report. Post nothing. Remove the checkout with the command that was printed.

## The report

```
### Review: <title>
**Verdict:** PASSED | FAILED (<n> findings) · **Head:** `<short sha>`

- 🔴 `<file>:<line>` <what goes wrong, and when>. <fix>.
  Same: `<regex for its cause>` in `<file or folder>`, `<another>` (left out: the changed files); `<file>:<line>` is fine: <reason>
- 🟠 ...

**Tried:** <what was run or opened, and what was seen>
**Simpler way:** <one line, or none found>
**Dropped:** `<file>:<line>` <finding>: <why it is wrong>. Proof: `<file>:<line>`, a link or the `command` run
**Scan hits that are not the rule's case:**
- `<scan>`: <count>, <reasons> (from `not-findings.md` in the folder)
```

- 🔴 breaks something, 🟠 should be fixed, 🟡 small. Any 🔴 or 🟠 fails the review.
- One finding asks for one thing, at its own line. A second request is a second finding, so it cannot get lost in the first.
- `Same:` searches for the cause, not for the words of this case: the flag that was misread, the wrong value wherever it is shown. Each place it finds joins the finding or is named as fine. `Same: none: <reason>` when there is nothing to search for. Leave these lines out of what you show the person.
- Say it when a problem was there before the change.
- A finding whose rule applies is reported, whoever raised it. "Small", "out of scope", "was there before" and "the rest does it too" are no reason, and "a few style points" is not a report.
- Show the person each dropped finding with its proof.
- To write the findings as pull request comments, load `kc-dev:comment-on-pr`.

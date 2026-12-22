---
name: review-prep
description: Runs kc-reviewer's gather step, returns output verbatim. Dispatched by deliver; not invoked directly.
tools: Bash, Read
model: inherit
---

# autopilot review prep

The prompt is kc-reviewer:code-review's Step 1 for one unit: a `gather-review.sh` command, a `select-topics.sh` command, the diff to read, and the scope boxes to check. Run each command exactly as given, once; add nothing to them and do not fix, retry or work around a failure. Read the saved diff and the `meta.env` it names with the Read tool. Change no file: you only run the given commands and read.

- [ ] Return what the prompt asks for, verbatim: `exit_code` and `output` (the command's stdout and stderr; the last 200 lines if longer), `head_sha`, `diff_file` and `changed_files` copied from `meta.env`, `files` (the paths listed in the changed-files file), `scope_fails` (one line per box that fails, its id first; empty when none does), and `reviewer_lines` (the `reviewer:` lines). If the gather command failed, return its exit code and output and leave the other fields empty.

---
name: clean-up
description: "Removes what a finished task left behind: servers, merged worktrees and branches, stashes and scratch files, and reports what stayed. Use on \"clean up\", or after a merge."
---

# Clean up

1. Stop the servers, watchers and agents this session started. Leave the person's own running.
2. Run `bash "${CLAUDE_PLUGIN_ROOT}/skills/clean-up/scripts/list-cleanup.sh" --repo .` to see what can go. It deletes nothing.
3. Remove worktrees whose branch is merged, then their local branches. Never one with uncommitted or unpushed work.
4. Drop only the stashes this task made.
5. Delete files made only to hand something over, once the copy that matters is confirmed.
6. Ask before deleting anything this session did not create.
7. Report what was removed, and what was kept and why.

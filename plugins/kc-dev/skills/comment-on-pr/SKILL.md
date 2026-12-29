---
name: comment-on-pr
description: "Writes pull request comments and replies to reviewers, and posts them on someone else's only after the person says so. Use when asked to draft, post or answer a pull request comment, however short."
---

# Comment on a pull request

## Writing

1. Load `kc-dev:write-for-humans` first.
2. Read the author's description, replies and code comments. Do not ask what they already answered.
3. Check each claim at the current head of the branch.
4. Leave out what the author would fix in seconds, unless the repo's own guide asks for it. Name in chat each one you left out.
5. One topic per comment, one to three sentences: what goes wrong for the user, why, what to do. Name every place the finding names.
6. Start with a label on its own line: **issue** (a defect), **suggestion** (a better way, with the reason), **question** (you truly do not know), **nitpick** (taste) or **praise**.
7. Add code only for a fix of one or two lines, and only after trying it.
8. Link tickets and pull requests; do not leave a bare number.
9. Save each draft to a file and run `bash "${CLAUDE_PLUGIN_ROOT}/skills/write-for-humans/scripts/check-writing.sh" --comments <file>...`. Fix what it prints, then read each draft back as `kc-dev:write-for-humans` says.
10. Comments from a review: put them in one file as GitHub takes them (`{"event", "commit_id", "comments": [{"path", "line", "body"}]}`) and run `bash "${CLAUDE_PLUGIN_ROOT}/skills/comment-on-pr/scripts/check-comments.sh" <report> <file>`. It names each finding that has no comment of its own. One you leave out goes in the report with its reason: ``**Left out:** `<file>:<line>` <reason>``. Run it again after every rewording.

## Someone else's pull request

1. Show every comment in chat exactly as it will be posted, with its file and line.
2. Stop and wait for a clear "post" given after they saw this text. "Looks good" about one comment, or a yes given before the last edit, does not count.
3. Post all comments as one review with the event `COMMENT`, with `KC_POST_APPROVED=1` in front of the command; a hook refuses the post without it. Never approve or request changes unless asked.
4. Read the review back and report the link.
5. Watch for the author's answer with the command the hook prints. After a push or a reply, review what changed and show the result; post nothing new without a yes. When `gh` has no `event` command or it fails, say that you are not watching.

## Your own pull request

- Fix and push first, then reply without asking: one sentence with the full commit SHA.
- Add a second sentence only when you decline or did it differently, with the reason.
- Answer every comment, bots included.
- Then run `bash "${CLAUDE_PLUGIN_ROOT}/skills/comment-on-pr/scripts/resolve-fixed-threads.sh" <pull request link>`. It resolves each thread answered with a commit, and names the ones that wait for you or the reviewer.

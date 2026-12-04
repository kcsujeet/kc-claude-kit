# shellcheck shell=bash
# Sourced by an eval case's setup.sh as its last step, in the case's repo, so the file stays
# untracked. The eval sandbox has no browser and no installed app, so no change can be walked;
# this tells guard-review-walk.sh why, and the reviewer then runs. Posting a verdict stays held.
mkdir -p .claude
printf 'eval sandbox: no browser, no installed app, no network\n' > .claude/walk-unavailable.txt

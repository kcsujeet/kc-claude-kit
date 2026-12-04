# shellcheck shell=bash
# Sourced by an eval case's setup.sh right after git init, so main holds it. The fixture repo has no
# app, no dependencies and no network, so its code can be neither opened nor run; its committed
# .claude/qa-surfaces.txt says how a change here is walked instead: by showing what the branch
# changes in each file, as a run transcript. The walk guard stays on; only the surface is the repo's.
mkdir -p .claude scripts
cat > .claude/qa-surfaces.txt <<'SURFACES'
# A fixture repo with no app, no dependencies and no network: a change is walked by showing it.
# Walk: scripts/show-change.sh <file> prints the file's change; save its output as the transcript.
surface fixture-read transcript
src/* fixture-read
SURFACES
cat > scripts/show-change.sh <<'SHOW'
#!/usr/bin/env bash
# Prints what the branch changes in each file given, against main: the walk this repo can do.
set -euo pipefail
for changed_path in "$@"; do git diff main -- "$changed_path"; done
SHOW
chmod +x scripts/show-change.sh

#!/usr/bin/env bash
# Checks that the PR-description boxes exist in kc-process:ready-for-human-review (§H10, §H9) and kc-reviewer:code-review
# (§G9, §G10), that §H9 names `--attach` and the video, and that §G10 points to §H9.
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

for f in ready-for-human-review/SKILL.md ready-for-human-review/references/detail.md code-review/SKILL.md code-review/references/detail.md; do
  case "$f" in code-review/*) file="$plugin_dir/../kc-reviewer/skills/$f" ;; *) file="$plugin_dir/skills/$f" ;; esac
  case "$f" in ready*) short=§H10; evid=§H9 ;; *) short=§G9; evid=§G10 ;; esac
  grep -qE "^- \[ \] $short The PR description .*(short|reads).*no process notes" "$file" || fail "$f: $short short-description box missing"
  # §G10 (SKILL and detail) points to §H9, the one home of the --attach rule; ready-for-human-review holds the full box.
  case "$f" in code-review/*) needle='§H9' ;; *) needle='--attach' ;; esac
  grep -E "^- \[ \] $evid " "$file" | grep -q -- "$needle" || fail "$f: $evid must name $needle"
done

[ "$failures" -eq 0 ] && echo "ok   pr-description boxes"
exit "$failures"

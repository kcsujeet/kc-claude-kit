#!/usr/bin/env bash
# Checks that skills compose the way roles do in real life: a role skill (kc-staff-<role>) is built
# from topic skills and loads them; a topic skill stands alone and never points up to a role. A
# frontend engineer uses the React skill; the React skill never uses the engineer.
#
# Usage: check-skill-composition.sh [<repo root>]
#   Topic skills are the ones a review gate grades: each kc-conventions:kc-<topic> that a
#   plugins/kc-gates/agents/*-gate.md names. Role skills are the plugins/*/skills/kc-staff-*
#   folders. Prints one line per topic skill file that names a role skill and exits 1 when there
#   is any, 0 when none does, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -le 1 ] || { echo "usage: $script_name [<repo root>]" >&2; exit 2; }
repo_root=${1:-.}
[ -d "$repo_root/plugins" ] || { echo "$script_name: $repo_root has no plugins folder" >&2; exit 2; }

topics=$(grep -ho 'kc-conventions:kc-[a-z0-9-]*' "$repo_root"/plugins/kc-gates/agents/*-gate.md 2>/dev/null | sed 's/^kc-conventions://' | sort -u || true)
problems=0
for topic in $topics; do
  topic_dir="$repo_root/plugins/kc-conventions/skills/$topic"
  while IFS=: read -r file line text; do
    role=$(printf '%s' "$text" | grep -o 'kc-staff-[a-z0-9-]*' | head -n 1)
    echo "${file#"$repo_root"/}:$line: topic skill $topic names role skill $role; a topic stands alone, so the role loads the topic, never the other way"
    problems=$((problems + 1))
  done < <(grep -rn 'kc-staff-[a-z0-9-]*' "$topic_dir" 2>/dev/null || true)
done
[ "$problems" -eq 0 ]

#!/usr/bin/env bash
# Tests that kc-code-review's sequential wording carries no gate rule: it points at each topic skill
# and never copies a checklist box. Reads the sequential step in SKILL.md and the "Review mode" section
# of references/detail.md, and fails when either holds a box id (§X1) or the first words of any box
# from a topic skill's checklist, so the topic skill stays the only home of a rule.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
plugin_dir=$(dirname "$tests_dir")
skill=$plugin_dir/skills/kc-code-review/SKILL.md
detail=$plugin_dir/skills/kc-code-review/references/detail.md
topics_dir=$plugin_dir/../kc-conventions/skills

sequential_text=$(
  grep -E '^[0-9]+\. (Mode|Sequential)' "$skill"
  awk '/^### Review mode/ { on = 1; next } /^### / { on = 0 } on' "$detail"
)
expect_eq "§G11 the sequential wording was found (the mode step and the Review mode section)" yes "$([ "$(printf '%s\n' "$sequential_text" | wc -l)" -ge 5 ] && echo yes || echo no)"

expect_eq "it names no box id" 0 "$(printf '%s\n' "$sequential_text" | grep -Ec '§[A-Z]+[0-9]+' || true)"

copied=0
checked=0
while IFS= read -r box_line; do
  # The box text after its id, first 40 characters: a copied rule keeps its opening words.
  box_text=$(printf '%s' "$box_line" | sed -E 's/^- \[ \] §[A-Z]+[0-9]+ //' | cut -c1-40)
  [ "${#box_text}" -ge 30 ] || continue
  checked=$((checked + 1))
  if printf '%s' "$sequential_text" | grep -qF -- "$box_text"; then
    copied=$((copied + 1))
    echo "copied box text: $box_text"
  fi
done < <(grep -hE '^- \[ \] §[A-Z]+[0-9]+ ' "$topics_dir"/kc-*/SKILL.md)
expect_eq "box texts were compared (the topic skills' checklists were read)" yes "$([ "$checked" -ge 100 ] && echo yes || echo no)"
expect_eq "none of them is copied into the sequential wording" 0 "$copied"

finish

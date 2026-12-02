#!/usr/bin/env bash
# Fails when the 16 design dimensions are named differently in the three places that hold them: the shape file
# checker (check-shape.sh --dimensions), the shape skill's checklist boxes (§SH1 to §SH16), and the reviewer's
# approach box detail (the "Design dimensions (§G5)" line). The reviewer may not name the engineer skill, so this
# repo-level script is what keeps its list from drifting. Prints each difference; exit 1 on any.
# Usage: check-shape-dimensions.sh [repo-root]
set -euo pipefail

root=${1:-$(cd "$(dirname "$0")/.." && pwd)}
checker="$root/plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh"
skill="$root/plugins/kc-engineer/skills/shape-the-change/SKILL.md"
review_detail="$root/plugins/kc-reviewer/skills/code-review/references/detail.md"

from_checker=$(bash "$checker" --dimensions)
from_skill=$(grep -E '^- \[ \] §SH([1-9]|1[0-6]) ' "$skill" | sed -E 's/^- \[ \] §SH[0-9]+ ([^:]+):.*/\1/' | tr '[:upper:]' '[:lower:]')
from_review=$(grep -E '^- Design dimensions \(§G5\): ' "$review_detail" | sed -E 's/^[^:]*: //; s/\.$//' | tr ',' '\n' | sed -E 's/^ +//')

status=0
compare() {
  if [ "$2" != "$from_checker" ]; then
    echo "$1 lists the dimensions differently from check-shape.sh --dimensions:"
    diff <(printf '%s\n' "$from_checker") <(printf '%s\n' "$2") | sed 's/^/  /' || true
    status=1
  fi
}
[ "$(printf '%s\n' "$from_checker" | wc -l | tr -d ' ')" -eq 16 ] || { echo "check-shape.sh --dimensions does not print 16 names"; status=1; }
compare "$skill" "$from_skill"
compare "$review_detail" "$from_review"
exit "$status"

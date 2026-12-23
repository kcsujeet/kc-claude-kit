#!/usr/bin/env bash
# Fails when a change since <base> makes a rule file longer (a skill, a skill reference, an agent or a
# rules page) without naming what holds the new text. The pull request description names it on one or
# more lines `held-by: <path>`, each a test or eval file the change adds lines to. A reword, a move
# or a removal needs nothing. Text added inside an existing line is not counted: that one is on the reader.
#
# Usage: scripts/check-lesson-proof.sh <base-ref> [--body-file <file>]
#   <base-ref>    the branch the change merges into
#   --body-file   the pull request description, for its `held-by:` lines
set -euo pipefail

usage() { echo "usage: scripts/check-lesson-proof.sh <base-ref> [--body-file <file>]" >&2; exit 2; }
[ "$#" -ge 1 ] || usage
base=$1
shift
body_file=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --body-file) [ "$#" -ge 2 ] || usage; body_file=$2; shift 2 ;;
    *) usage ;;
  esac
done
if [ -n "$body_file" ] && [ ! -r "$body_file" ]; then
  echo "cannot read $body_file" >&2
  exit 2
fi

merge_base=$(git merge-base "$base" HEAD) || {
  echo "$base and HEAD share no commit, so there is no change to check; check the base branch" >&2
  exit 2
}

# Rule files that gain more lines than they lose, blank ones aside. Each file stands alone: what
# another file lost does not pay for it. Renames are followed, so a file only moved gains nothing.
# Paths are read unquoted, so a non-ASCII name still matches; git ends one that has a space in a tab.
grown_files=$(git -c core.quotePath=false diff --unified=0 -M --no-color --no-ext-diff "$merge_base" HEAD -- plugins/ \
  | awk '
      function report() {
        if (path ~ /^plugins\/[^\/]+\/(skills\/.+|agents\/[^\/]+|rules\/[^\/]+)\.md$/ && gained > lost)
          printf "       %s (gains %d lines, loses %d)\n", path, gained, lost
      }
      /^diff --git / { report(); path = ""; gained = lost = in_hunk = 0; next }
      /^@@ / { in_hunk = 1; next }
      !in_hunk && /^\+\+\+ b\// { path = substr($0, 7); sub(/\t$/, "", path); next }
      in_hunk && /^\+/ && substr($0, 2) ~ /[^ \t\r]/ { gained++ }
      in_hunk && /^-/ && substr($0, 2) ~ /[^ \t\r]/ { lost++ }
      END { report() }')
if [ -z "$grown_files" ]; then
  echo "ok   no rule file grew"
  exit 0
fi

# Eval and test files the change adds lines to: one it deletes, only takes lines from or only
# renames proves nothing. With -z, numstat gives a rename's old and new path on lines of their own
# after an empty path field; the new path is the one kept.
changed_proof_files=$(git -c core.quotePath=false diff --numstat -z -M "$merge_base" HEAD | tr '\0' '\n' \
  | awk -F '\t' '
      paths_to_skip > 0 { paths_to_skip--; if (paths_to_skip == 0 && added > 0) print; next }
      { added = $1 + 0 }
      $3 == "" { paths_to_skip = 2; next }
      added > 0 { print $3 }' \
  | grep -E '^(plugins/[^/]+/(evals|tests)/|scripts/tests/)' || true)

# A description edited on the web ends its lines in `\r`, and may leave trailing spaces.
# shellcheck disable=SC2016 # the backticks are literal: a path may be written in them.
holders=$([ -z "$body_file" ] || sed -nE 's/^[[:space:]]*held-by:[[:space:]]*(.*)$/\1/Ip' "$body_file" | sed -E 's/[[:space:]]+$//; s/^`(.*)`$/\1/' | grep -v '^$' || true)
missing_holders=""
while IFS= read -r holder; do
  [ -n "$holder" ] || continue
  grep -qxF -- "$holder" <<< "$changed_proof_files" || missing_holders="$missing_holders $holder"
done <<< "$holders"
if [ -n "$holders" ] && [ -z "$missing_holders" ]; then
  echo "ok   rules added, held by: $(tr '\n' ' ' <<< "$holders")"
  exit 0
fi

echo "FAIL these rule files gain more lines than they lose, so this adds a rule:"
printf '%s\n' "$grown_files"
if [ -n "$missing_holders" ]; then
  echo "     These held-by files are not test or eval files the change adds lines to:$missing_holders"
fi
echo "     Name what holds the new text, a test or eval file this change adds lines to,"
echo "     in the pull request description: held-by: <path>"
exit 1

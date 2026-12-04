#!/usr/bin/env bash
# simplicity §P1: each long string literal an added line writes that another file of the repo already
# holds, so a test, fixture or second module that copies a value instead of naming its source is
# listed, tests included. The copy goes stale the day the source changes, and a test that copies its
# expected value from the code proves nothing about it.
#
# Usage: repeated-literals.sh <diff-file|-> [<repo-root>] [--min <characters>]
#   --min   the shortest literal checked (default 20): shorter strings repeat by chance (labels, keys)
#
# Reads the quoted strings ("...", '...', `...`) of every added line, at least --min characters
# between the quotes, and looks each up in the repo's tracked files (`git grep -F`), the added line's
# own file left out. Prints `path:line: [repeated literal] "<start of the literal>" also at
# <path>:<line>` per hit, naming the first other file. Reference the source's name (a constant, a
# default object, a translation key, a fixture builder) instead of the copy, or say why both stay.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

usage_tail=" [<repo-root>] [--min <characters>]"
[ "$#" -ge 1 ] || kc_require_diff_arg "$(basename "$0")" "" "$usage_tail"
diff_file=$1
shift
repo_root=.
min_length=20
while [ "$#" -gt 0 ]; do
  case "$1" in
    --min) [ "$#" -ge 2 ] || kc_require_diff_arg "$(basename "$0")" "" "$usage_tail"; min_length=$2; shift 2 ;;
    *) repo_root=$1; shift ;;
  esac
done
kc_require_diff_arg "$(basename "$0")" "$diff_file" "$usage_tail"
case "$min_length" in '' | *[!0-9]*) kc_require_diff_arg "$(basename "$0")" "" "$usage_tail" ;; esac

shown_length=40
kc_added_lines "$diff_file" | while IFS=$'\t' read -r added_path added_line added_text; do
  printf '%s\n' "$added_text" \
    | { grep -oE "\"[^\"\\\\]{$min_length,}\"|'[^'\\\\]{$min_length,}'|\`[^\`\\\\]{$min_length,}\`" || true; } \
    | sed -E 's/^.(.*).$/\1/' \
    | sort -u \
    | while IFS= read -r literal; do
        # git grep exits 1 when nothing matches; only a status above 1 is an error.
        other_hit=$(git -C "$repo_root" grep -n -I -F --no-color -e "$literal" -- . ":(exclude)$added_path" 2>/dev/null | head -n 1 || true)
        [ -n "$other_hit" ] || continue
        other_location=$(printf '%s' "$other_hit" | cut -d: -f1-2)
        shown=$literal
        [ "${#literal}" -le "$shown_length" ] || shown="${literal:0:shown_length}..."
        printf '%s:%s: [repeated literal] "%s" also at %s\n' "$added_path" "$added_line" "$shown" "$other_location"
      done
done

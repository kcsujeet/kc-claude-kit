#!/usr/bin/env bash
# simplicity §P4: what the repo already has for each thing the diff writes by hand, so a reuse is
# searched for, not assumed. A box that lists what the diff reuses cannot show what it missed; this
# sweep lists the candidates, and each hit gets a verdict (reuse it, or why the new one differs).
#
# Usage: existing-matches.sh <diff-file|-> [repo-root]
# Three searches over the lines the diff adds in non-test code files, each against the repo's other
# tracked files (repo-root, default the current directory; files the diff touches are left out):
#   - a new declaration (function, constant, class, type) whose name shares at least two content
#     words with a declaration already in the repo (isPaidOrder and isOrderPaid, toContact and
#     toContactCard), or has the same name: a helper or check that may already exist;
#   - a field compared with a literal or an enum member (order.status === 'paid', order.status !==
#     Status.PAID) that the repo already compares the same way: a domain check whose owner may
#     already return it as a named value;
#   - a regular-expression literal of 8 or more characters that the repo already holds.
# Prints `path:line: <what> also at <file:line>[, <file:line>]` per hit, at most 3 places each.
# Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" |
  KC_CODE=$KC_CODE_PATHS KC_TEST=$KC_TEST_PATHS awk -F '\t' '$1 ~ ENVIRON["KC_CODE"] && $1 !~ ENVIRON["KC_TEST"]' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0
# Lines the diff adds are not matches of themselves.
awk -F '\t' '{ print $1 ":" $2 }' "$work_dir/added.tsv" > "$work_dir/added-locations.txt"

# The repo's code files: tracked, not tests. A file the diff changes is searched too, outside the
# lines it adds: the helper the diff should have used often sits beside it.
git -C "$repo_root" ls-files 2>/dev/null |
  KC_CODE=$KC_CODE_PATHS KC_TEST=$KC_TEST_PATHS awk '$0 ~ ENVIRON["KC_CODE"] && $0 !~ ENVIRON["KC_TEST"]' > "$work_dir/files.txt" || true
[ -s "$work_dir/files.txt" ] || exit 0

# Top-level helpers and constants only: a local variable is not something to reuse, and a type or
# component name (capitalised) is graded by the topics that own types and components.
declaration_pattern='^(export[[:space:]]+)?(default[[:space:]]+)?(async[[:space:]]+)?(const|let|var|function|def)[[:space:]]+[a-z_$][A-Za-z0-9_$]*|^(export[[:space:]]+)?const[[:space:]]+[A-Z][A-Z0-9_]+[[:space:]]*='
# Every declaration in those files, as name<TAB>path:line.
(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -nE "$declaration_pattern" 2>/dev/null || true) |
  awk '{
    location = $0; sub(/:.*/, "", location)
    rest = substr($0, length(location) + 2)
    line = rest; sub(/:.*/, "", line)
    text = substr(rest, length(line) + 2)
    sub(/^[ \t]*(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?(const|let|var|function|class|type|interface|enum|def)[ \t]+/, "", text)
    match(text, /^[A-Za-z_$][A-Za-z0-9_$]*/)
    if (RLENGTH > 0) printf "%s\t%s:%s\n", substr(text, 1, RLENGTH), location, line
  }' > "$work_dir/declarations.tsv"

# Field-to-literal comparisons and regex literals in the repo, as grep's path:line:text.
(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -nE "\.[A-Za-z_][A-Za-z0-9_]*[[:space:]]*[!=]==?[[:space:]]*(['\"][^'\"]+['\"]|[A-Z][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*)|([=>(,:!&|?]|return)[[:space:]]*/[^/ ]{8,}/[gimsuy]*" 2>/dev/null || true) > "$work_dir/literals.txt"

awk -F '\t' -v declarations="$work_dir/declarations.tsv" -v literals="$work_dir/literals.txt" -v added_locations="$work_dir/added-locations.txt" '
  # The content words of a name: camelCase and snake_case split, lowercased, plural s dropped, and
  # words that say nothing about the subject left out.
  function words(name, into,    spaced, parts, n, i, w, count) {
    spaced = name
    gsub(/[_$]+/, " ", spaced)
    while (match(spaced, /[a-z0-9][A-Z]/)) spaced = substr(spaced, 1, RSTART) " " substr(spaced, RSTART + 1)
    while (match(spaced, /[A-Z][A-Z][a-z]/)) spaced = substr(spaced, 1, RSTART) " " substr(spaced, RSTART + 1)
    n = split(tolower(spaced), parts, / +/)
    split("", into); count = 0
    for (i = 1; i <= n; i++) {
      w = parts[i]
      if (length(w) > 3) sub(/s$/, "", w)
      if (length(w) < 3 || w in stop) continue
      if (!(w in into)) { into[w] = 1; count++ }
    }
    return count
  }
  # The comparisons and regex literals of a line, as keys in into.
  function literal_keys(text, into,    rest, piece, field, value, n) {
    split("", into); n = 0; rest = text
    while (match(rest, /\.[A-Za-z_][A-Za-z0-9_]*[ \t]*[!=]==?[ \t]*(["\047][^"\047]+["\047]|[A-Z][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*)/)) {
      piece = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
      field = piece; sub(/^\./, "", field); sub(/[ \t]*[!=].*$/, "", field)
      value = piece; sub(/^[^=]*=+[ \t]*/, "", value)
      into["field " field " compared with " value] = 1; n++
    }
    rest = text
    if (text ~ /^[ \t]*(import|export[ \t].*from)[ \t]/) return n
    while (match(rest, /([=>(,:!&|?]|return)[ \t]*\/[^\/ ]{8,}\/[gimsuy]*/)) {
      piece = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
      sub(/^[^\/]*/, "", piece)
      if (piece ~ /[\\^$*+?()[{|]/) { into["regex " piece] = 1; n++ }
    }
    return n
  }
  BEGIN {
    split("get set has use make build create handle with from the and for new default value data item list util utils helper prop props state type option config result id ids not all any", s, " ")
    for (i in s) stop[s[i]] = 1
    while ((getline line < added_locations) > 0) added[line] = 1
    while ((getline line < declarations) > 0) {
      split(line, f, "\t")
      if (f[2] in added) continue
      n_decl++
      decl_name[n_decl] = f[1]; decl_at[n_decl] = f[2]
    }
    while ((getline line < literals) > 0) {
      at = line; sub(/:.*/, "", at); rest = substr(line, length(at) + 2)
      ln = rest; sub(/:.*/, "", ln); text = substr(rest, length(ln) + 2)
      if ((at ":" ln) in added) continue
      literal_keys(text, keys)
      for (k in keys) if (!((k, at ":" ln) in seen_literal)) {
        seen_literal[k, at ":" ln] = 1
        literal_places[k] = (k in literal_places) ? literal_places[k] ", " at ":" ln : at ":" ln
      }
    }
  }
  {
    path = $1; ln = $2; text = $0; sub(/^[^\t]*\t[^\t]*\t/, "", text)
    probe = text
    if (text ~ /^(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?(const|let|var|function|def)[ \t]+([a-z_$]|[A-Z][A-Z0-9_]+[ \t]*=)/ && sub(/^(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?(const|let|var|function|def)[ \t]+/, "", probe) && match(probe, /^[A-Za-z_$][A-Za-z0-9_$]*/)) {
      name = substr(probe, 1, RLENGTH)
      own = words(name, own_words)
      if (own > 0 && length(name) >= 4) {
        found = ""; shown = 0
        for (d = 1; d <= n_decl && shown < 3; d++) {
          other = decl_name[d]
          if (other == name) { found = found (shown ? ", " : "") other " (" decl_at[d] ")"; shown++; continue }
          if (own < 2) continue
          words(other, other_words); shared = 0
          for (w in own_words) if (w in other_words) shared++
          if (shared >= 2 && shared * 2 >= own) { found = found (shown ? ", " : "") other " (" decl_at[d] ")"; shown++ }
        }
        if (shown) printf "%s:%s: %s also at %s\n", path, ln, name, found
      }
    }
    if (literal_keys(text, keys) > 0) for (k in keys) if (k in literal_places) {
      places = literal_places[k]; n = split(places, p, ", ")
      if (n > 3) places = p[1] ", " p[2] ", " p[3] " and " (n - 3) " more"
      printf "%s:%s: %s also at %s\n", path, ln, k, places
    }
  }
' "$work_dir/added.tsv"

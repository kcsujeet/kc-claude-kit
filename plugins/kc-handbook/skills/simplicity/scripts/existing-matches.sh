#!/usr/bin/env bash
# The reuse search (kc-reviewer skeptic §SK2, run from here): what the repo already has for each thing the diff writes by hand, so a reuse is
# searched for, not assumed. A box that lists what the diff reuses cannot show what it missed; this
# sweep lists the candidates, and each hit gets a verdict (reuse it, or why the new one differs).
#
# Usage: existing-matches.sh <diff-file|-> [repo-root]
# Three searches over the lines the diff adds in non-test code files, each against the repo's other
# tracked files (repo-root, default the current directory; the lines the diff adds are left out):
#   - a new top-level function or constant whose name shares at least two content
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
# A name word shorter than MIN_WORD_LENGTH says nothing (id, to), and a name shorter than
# MIN_NAME_LENGTH is too generic to search; MIN_SHARED_WORDS shared content words make a likely
# duplicate; MAX_PLACES keeps a hit short; a regex shorter than MIN_REGEX_LENGTH is too common.
readonly MIN_WORD_LENGTH=3
readonly MIN_NAME_LENGTH=4
readonly MIN_SHARED_WORDS=2
readonly MAX_PLACES=3
readonly MIN_REGEX_LENGTH=8
# The keywords before a declared name, an ERE that grep and both awk programs below use.
readonly DECLARATION_PREFIX='^(export[[:space:]]+)?(default[[:space:]]+)?(async[[:space:]]+)?(const|let|var|function|def)[[:space:]]+'
# A declared name, at the start of what follows the keywords.
readonly NAME_PATTERN='^[A-Za-z_$][A-Za-z0-9_$]*'
# A declared name: a lowercase helper, or an UPPER_CASE constant assigned a value.
readonly DECLARATION_START="${DECLARATION_PREFIX}([a-z_\$]|[A-Z][A-Z0-9_]+[[:space:]]*=)"
work_dir=$(kc_make_work_dir "$1")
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
# Every declaration in those files, as name<TAB>path:line.
(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -nE "$DECLARATION_START" 2>/dev/null || true) |
  awk -v declaration_prefix="$DECLARATION_PREFIX" -v name_pattern="$NAME_PATTERN" '{
    location = $0; sub(/:.*/, "", location)
    rest = substr($0, length(location) + 2)
    line = rest; sub(/:.*/, "", line)
    text = substr(rest, length(line) + 2)
    sub(declaration_prefix, "", text)
    match(text, name_pattern)
    if (RLENGTH > 0) printf "%s\t%s:%s\n", substr(text, 1, RLENGTH), location, line
  }' > "$work_dir/declarations.tsv"

# Field-to-literal comparisons and regex literals in the repo, as grep's path:line:text.
(cd "$repo_root" && tr '\n' '\0' < "$work_dir/files.txt" | xargs -0 grep -nE "\.[A-Za-z_][A-Za-z0-9_]*[[:space:]]*[!=]==?[[:space:]]*(['\"][^'\"]+['\"]|[A-Z][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*)|([=>(,:!&|?]|return)[[:space:]]*/[^/ ]{$MIN_REGEX_LENGTH,}/[gimsuy]*" 2>/dev/null || true) > "$work_dir/literals.txt"

awk -F '\t' -v declarations="$work_dir/declarations.tsv" -v literals="$work_dir/literals.txt" \
  -v added_locations="$work_dir/added-locations.txt" -v declaration_prefix="$DECLARATION_PREFIX" -v declaration_start="$DECLARATION_START" \
  -v name_pattern="$NAME_PATTERN" \
  -v min_word_length="$MIN_WORD_LENGTH" -v min_name_length="$MIN_NAME_LENGTH" \
  -v min_shared_words="$MIN_SHARED_WORDS" -v max_places="$MAX_PLACES" -v min_regex_length="$MIN_REGEX_LENGTH" '
  # The content words of a name: camelCase and snake_case split, lowercased, plural s dropped, and
  # words that say nothing about the subject left out.
  function get_name_words(name, into,    spaced, parts, n, i, w, count) {
    spaced = name
    gsub(/[_$]+/, " ", spaced)
    while (match(spaced, /[a-z0-9][A-Z]/)) spaced = substr(spaced, 1, RSTART) " " substr(spaced, RSTART + 1)
    while (match(spaced, /[A-Z][A-Z][a-z]/)) spaced = substr(spaced, 1, RSTART) " " substr(spaced, RSTART + 1)
    n = split(tolower(spaced), parts, / +/)
    split("", into); count = 0
    for (i = 1; i <= n; i++) {
      w = parts[i]
      if (length(w) > min_word_length) sub(/s$/, "", w)
      if (length(w) < min_word_length || w in stop) continue
      if (!(w in into)) { into[w] = 1; count++ }
    }
    return count
  }
  # The comparisons and regex literals of a line, as keys in into.
  function get_literal_keys(text, into,    rest, piece, field, value) {
    split("", into); rest = text
    while (match(rest, /\.[A-Za-z_][A-Za-z0-9_]*[ \t]*[!=]==?[ \t]*(["\047][^"\047]+["\047]|[A-Z][A-Za-z0-9_]*\.[A-Za-z_][A-Za-z0-9_]*)/)) {
      piece = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
      field = piece; sub(/^\./, "", field); sub(/[ \t]*[!=].*$/, "", field)
      value = piece; sub(/^[^=]*=+[ \t]*/, "", value)
      into["field " field " compared with " value] = 1
    }
    rest = text
    if (text ~ /^[ \t]*(import|export[ \t].*from)[ \t]/) return
    while (match(rest, regex_literal)) {
      piece = substr(rest, RSTART, RLENGTH); rest = substr(rest, RSTART + RLENGTH)
      sub(/^[^\/]*/, "", piece)
      if (piece ~ /[\\^$*+?()[{|]/) into["regex " piece] = 1
    }
  }
  # The name a top-level declaration line declares, or "" for any other line.
  function get_declared_name(text,    probe) {
    if (text !~ declaration_start) return ""
    probe = text
    sub(declaration_prefix, "", probe)
    if (!match(probe, name_pattern)) return ""
    return substr(probe, 1, RLENGTH)
  }
  # Whether a repo declaration shares enough content words with the new name.
  function shares_name_words(other, name_word_count,    shared, w) {
    if (name_word_count < min_shared_words) return 0
    get_name_words(other, other_words); shared = 0
    for (w in name_words) if (w in other_words) shared++
    # ...and at least half the words of the new name, so a long name is not matched on two of many.
    return shared >= min_shared_words && shared >= name_word_count / 2
  }
  # The repo declarations a new name may duplicate, at most max_places of them.
  function list_matching_declarations(name, name_word_count,    d, other, shown, found) {
    for (d = 1; d <= n_decl && shown < max_places; d++) {
      other = decl_name[d]
      if (other != name && !shares_name_words(other, name_word_count)) continue
      found = found (shown ? ", " : "") other " (" decl_at[d] ")"; shown++
    }
    return found
  }
  # Where a literal key already sits: the first max_places places and how many more.
  function summarize_places(k,    places, n, p, i) {
    places = literal_places[k]; n = split(places, p, ", ")
    if (n <= max_places) return places
    places = p[1]
    for (i = 2; i <= max_places; i++) places = places ", " p[i]
    return places " and " (n - max_places) " more"
  }
  BEGIN {
    regex_literal = "([=>(,:!&|?]|return)[ \t]*/[^/ ]{" min_regex_length ",}/[gimsuy]*"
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
      get_literal_keys(text, keys)
      for (k in keys) if (!((k, at ":" ln) in seen_literal)) {
        seen_literal[k, at ":" ln] = 1
        literal_places[k] = (k in literal_places) ? literal_places[k] ", " at ":" ln : at ":" ln
      }
    }
  }
  {
    path = $1; ln = $2; text = $0; sub(/^[^\t]*\t[^\t]*\t/, "", text)
    name = get_declared_name(text)
    name_word_count = get_name_words(name, name_words)
    found = ""
    if (name_word_count > 0 && length(name) >= min_name_length) found = list_matching_declarations(name, name_word_count)
    if (found != "") printf "%s:%s: %s also at %s\n", path, ln, name, found
    get_literal_keys(text, keys)
    for (k in keys) if (k in literal_places) printf "%s:%s: %s also at %s\n", path, ln, k, summarize_places(k)
  }
' "$work_dir/added.tsv"

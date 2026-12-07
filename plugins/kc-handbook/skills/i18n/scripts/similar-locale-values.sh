#!/usr/bin/env bash
# i18n §I3: a message the diff adds to a locale file whose text the locale tree already holds, the same
# or nearly ("Mark as shipped" beside "Mark as Shipped.", "Storefront manager" beside "Storefront
# manager agent"). The literal value grep of locale-duplicates.sh misses a change of case, punctuation,
# a placeholder name or one extra word; this lists them so the existing key can be reused.
#
# Usage: similar-locale-values.sh <diff-file|-> [repo-root]
# Reads the lines the diff adds to .json, .yml and .yaml files under a folder named locale, locales,
# i18n, lang, translations or messages, and compares each added value with every other value in the
# tracked files of the same extension under that folder (repo-root, default the current directory):
#   - same text: equal after lowercasing, dropping punctuation and naming every placeholder alike;
#   - similar text: sharing at least MIN_SHARED_WORDS content words and at least half of the new
#     value's content words.
# Prints `path:line: text [same text at path:line]` or `[similar text at path:line "<value>"]`, at most
# MAX_PLACES places. Built for recall: each hit gets a verdict (reuse the key, or why the meaning
# differs). Exits 0 with or without hits, 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
# A word shorter than MIN_WORD_LENGTH says nothing (to, a); MIN_SHARED_WORDS shared content words make
# a likely duplicate; MAX_PLACES keeps a hit short.
readonly MIN_WORD_LENGTH=3
readonly MIN_SHARED_WORDS=2
readonly MAX_PLACES=3
readonly LOCALE_PATH='(^|/)(locale|locales|i18n|lang|translations|messages)/.*\.(json|ya?ml)$'

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" | awk -F '\t' -v locale_path="$LOCALE_PATH" '$1 ~ locale_path' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0
awk -F '\t' '{ print $1 ":" $2 }' "$work_dir/added.tsv" > "$work_dir/added-locations.txt"

# The locale roots the diff touches: each path up to its locale folder, with the extension.
awk -F '\t' '{
  root = $1; sub(/\/[^\/]*$/, "", root)
  while (root != "" && root !~ /(^|\/)(locale|locales|i18n|lang|translations|messages)$/) { if (root !~ /\//) { root = ""; break } sub(/\/[^\/]*$/, "", root) }
  extension = $1; sub(/^.*\./, "", extension); sub(/^yml$/, "yaml", extension)
  if (root != "") print root "\t" extension
}' "$work_dir/added.tsv" | sort -u > "$work_dir/roots.tsv"

# Every value in those trees, as path:line<TAB>text.
git -C "$repo_root" ls-files 2>/dev/null > "$work_dir/tracked.txt" || true
while IFS=$'\t' read -r root extension; do
  awk -v root="$root/" -v extension="$extension" '
    index($0, root) == 1 { e = $0; sub(/^.*\./, "", e); sub(/^yml$/, "yaml", e); if (e == extension) print }
  ' "$work_dir/tracked.txt"
done < "$work_dir/roots.tsv" | sort -u | while IFS= read -r locale_file; do
  [ -f "$repo_root/$locale_file" ] || continue
  awk -v path="$locale_file" '{ printf "%s:%d\t%s\n", path, FNR, $0 }' "$repo_root/$locale_file"
done > "$work_dir/values.tsv"

awk -F '\t' -v values="$work_dir/values.tsv" -v added_locations="$work_dir/added-locations.txt" \
  -v min_word_length="$MIN_WORD_LENGTH" -v min_shared="$MIN_SHARED_WORDS" -v max_places="$MAX_PLACES" '
  # The message of a locale line: a JSON "key": "value" or a YAML key: value, or "" for any other line.
  function message(text,   value) {
    if (match(text, /^[ \t]*"[^"]+"[ \t]*:[ \t]*"/)) {
      value = substr(text, RLENGTH + 1); sub(/"[ \t]*,?[ \t]*$/, "", value); return value
    }
    if (match(text, /^[ \t]*[A-Za-z0-9_.-]+[ \t]*:[ \t]+[^ \t|>{\[&*#]/)) {
      value = substr(text, RLENGTH); sub(/[ \t]+#.*$/, "", value); gsub(/^["\047]|["\047][ \t]*$/, "", value); return value
    }
    return ""
  }
  function normalized(value,   out) {
    out = tolower(value)
    gsub(/\{[^}]*\}|%\{[^}]*\}|%[sd]|\{\{[^}]*\}\}/, " {} ", out)
    gsub(/[^a-z0-9{} ]/, " ", out); gsub(/ +/, " ", out); gsub(/^ | $/, "", out)
    return out
  }
  # One form per word family, so "scoring", "scores" and "score" match: -ies to -y, then one of
  # -ing, -ed, -es, -s, -e, keeping at least min_word_length letters.
  function stem(w,   base) {
    if (length(w) <= min_word_length) return w
    if (sub(/ies$/, "y", w)) return w
    base = w
    if (sub(/(ing|ed|es)$/, "", base) && length(base) >= min_word_length) return base
    base = w
    if (sub(/[se]$/, "", base) && length(base) >= min_word_length) return base
    return w
  }
  function content_words(value, into,   parts, n, i, w, count) {
    split("", into); count = 0
    n = split(normalized(value), parts, " ")
    for (i = 1; i <= n; i++) {
      w = parts[i]
      w = stem(w)
      if (length(w) < min_word_length || w in stop || w == "{}") continue
      if (!(w in into)) { into[w] = 1; count++ }
    }
    return count
  }
  BEGIN {
    split("the and for with from your you this that are was not all any our has have will can its into of on to in at by", s, " ")
    for (i in s) stop[s[i]] = 1
    while ((getline line < added_locations) > 0) added[line] = 1
    while ((getline line < values) > 0) {
      at = line; sub(/\t.*$/, "", at); if (at in added) continue
      text = substr(line, length(at) + 2); value = message(text)
      if (value == "") continue
      n++; value_at[n] = at; value_text[n] = value; value_norm[n] = normalized(value)
    }
  }
  {
    text = $0; sub(/^[^\t]*\t[^\t]*\t/, "", text)
    value = message(text); if (value == "") next
    norm = normalized(value); word_count = content_words(value, mine)
    # Rank every match, same text first, then by shared words (the shorter text first on a tie), and show the best max_places.
    found = ""; matches = 0
    for (i = 1; i <= n; i++) {
      if (value_norm[i] == norm && norm != "") { matches++; rank[matches] = 100000; place[matches] = "same text at " value_at[i]; continue }
      if (word_count < min_shared) continue
      their_count = content_words(value_text[i], theirs); shared = 0
      for (w in mine) if (w in theirs) shared++
      if (shared >= min_shared && shared * 2 >= word_count) { matches++; rank[matches] = shared * 100 - (their_count < 99 ? their_count : 99); place[matches] = "similar text at " value_at[i] " \"" value_text[i] "\"" }
    }
    for (shown = 0; shown < max_places && shown < matches; shown++) {
      best = 0
      for (i = 1; i <= matches; i++) if (rank[i] >= 0 && (best == 0 || rank[i] > rank[best])) best = i
      found = found (shown ? ", " : "") place[best]; rank[best] = -1
    }
    if (found != "") printf "%s:%s: %s [%s]\n", $1, $2, text, found
  }
' "$work_dir/added.tsv"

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
#     value's content words, or filling a template: the other message has a placeholder (a rich-text tag
#     with nothing inside counts as one) and all its content words are in the new one, which has one too.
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
# A word shorter than MIN_WORD_LENGTH says nothing (to, a); MIN_SHARED_WORDS shared content words,
# at least MIN_SHARED_PERCENT of the added message's own, make a likely duplicate (a long message
# sharing two common words with another is not one); MAX_PLACES keeps a hit short.
readonly MIN_WORD_LENGTH=3
readonly MIN_SHARED_WORDS=2
readonly MIN_SHARED_PERCENT=50
readonly MAX_PLACES=3
readonly LOCALE_PATH='(^|/)(locale|locales|i18n|lang|translations|messages)/.*\.(json|ya?ml)$'

work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat "$1" > "$work_dir/review.diff"
kc_added_lines "$work_dir/review.diff" | awk -F '\t' -v locale_path="$LOCALE_PATH" '$1 ~ locale_path' > "$work_dir/added.tsv"
[ -s "$work_dir/added.tsv" ] || exit 0
awk -F '\t' '{ print $1 ":" $2 }' "$work_dir/added.tsv" > "$work_dir/added-locations.txt"

# The locale roots the diff touches, with the extension: each path up to its locale folder, and one
# folder further when the file sits below one (a language folder: locales/en/), so other languages
# are not compared with it.
awk -F '\t' '{
  root = $1; sub(/\/[^\/]*$/, "", root)
  child = ""
  while (root != "" && root !~ /(^|\/)(locale|locales|i18n|lang|translations|messages)$/) {
    if (root !~ /\//) { root = ""; break }
    child = root
    sub(/\/[^\/]*$/, "", root)
  }
  if (root != "" && child != "") root = child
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
  -v min_word_length="$MIN_WORD_LENGTH" -v min_shared="$MIN_SHARED_WORDS" -v min_shared_percent="$MIN_SHARED_PERCENT" -v max_places="$MAX_PLACES" '
  # The message of a locale line: a JSON "key": "value" or a YAML key: value, or "" for any other line.
  function get_message_text(text,   value) {
    if (match(text, /^[ \t]*"[^"]+"[ \t]*:[ \t]*"/)) {
      value = substr(text, RLENGTH + 1)
      sub(/"[ \t]*,?[ \t]*$/, "", value)
      return value
    }
    if (match(text, /^[ \t]*[A-Za-z0-9_.-]+[ \t]*:[ \t]+[^ \t|>{\[&*#]/)) {
      value = substr(text, RLENGTH)
      sub(/[ \t]+#.*$/, "", value)
      gsub(/^["\047]|["\047][ \t]*$/, "", value)
      return value
    }
    return ""
  }
  function normalize_value(value,   out) {
    out = tolower(value)
    # A rich-text tag with nothing inside (<time></time>, <br/>) is a placeholder; any other tag is markup.
    gsub(/<[a-z][a-z0-9]*[^>]*><\/[a-z][a-z0-9]*>|<[a-z][^>]*\/>/, " {} ", out)
    gsub(/<\/?[a-z][^>]*>/, " ", out)
    gsub(/\{[^}]*\}|%\{[^}]*\}|%[sd]|\{\{[^}]*\}\}/, " {} ", out)
    gsub(/[^a-z0-9{} ]/, " ", out); gsub(/ +/, " ", out); gsub(/^ | $/, "", out)
    return out
  }
  # One form per word family, so "scoring", "scores" and "score" match: -ies to -y, then one of
  # -ing, -ed, -es, -s, -e, keeping at least min_word_length letters.
  function get_stem(word,   base) {
    if (length(word) <= min_word_length) return word
    if (sub(/ies$/, "y", word)) return word
    base = word
    if (sub(/(ing|ed|es)$/, "", base) && length(base) >= min_word_length) return base
    base = word
    if (sub(/[se]$/, "", base) && length(base) >= min_word_length) return base
    return word
  }
  function collect_content_words(value, into,   parts, n, i, word, count) {
    split("", into); count = 0
    n = split(normalize_value(value), parts, " ")
    for (i = 1; i <= n; i++) {
      # A stopword is dropped before stemming: "notes" stems to "not", which is a word to keep.
      if (length(parts[i]) < min_word_length || parts[i] in stop || parts[i] == "{}") continue
      word = get_stem(parts[i])
      if (!(word in into)) { into[word] = 1; count++ }
    }
    return count
  }
  # Match a ranks above match b: same text first, then more shared words, then the shorter text.
  function is_ranked_above(a, b) {
    if (match_same[a] != match_same[b]) return match_same[a] > match_same[b]
    if (match_shared[a] != match_shared[b]) return match_shared[a] > match_shared[b]
    return match_length[a] < match_length[b]
  }
  BEGIN {
    split("the and for with from your you this that are was not all any our has have will can its into of on to in at by", s, " ")
    for (i in s) stop[s[i]] = 1
    while ((getline line < added_locations) > 0) added[line] = 1
    while ((getline line < values) > 0) {
      at = line
      sub(/\t.*$/, "", at)
      if (at in added) continue
      text = substr(line, length(at) + 2)
      value = get_message_text(text)
      if (value == "") continue
      n++
      value_at[n] = at
      value_text[n] = value
      value_norm[n] = normalize_value(value)
    }
  }
  {
    text = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", text)
    value = get_message_text(text)
    if (value == "") next
    norm = normalize_value(value)
    word_count = collect_content_words(value, mine)
    matches = 0
    for (i = 1; i <= n; i++) {
      is_same_text = value_norm[i] == norm && norm != ""
      if (is_same_text) {
        matches++
        match_same[matches] = 1
        match_shared[matches] = 0
        match_length[matches] = 0
        place[matches] = "same text at " value_at[i]
        continue
      }
      their_count = collect_content_words(value_text[i], theirs)
      shared = 0
      for (word in mine) if (word in theirs) shared++
      shares_enough_words = word_count >= min_shared && shared >= min_shared && shared * 100 >= word_count * min_shared_percent
      # A template: their message has a placeholder and every one of its content words is in this one,
      # which has a placeholder too ("Shipped on {date}" in "Shipped, arrives about <time></time>").
      fills_template = their_count > 0 && shared == their_count && index(value_norm[i], "{}") > 0 && index(norm, "{}") > 0
      if (!shares_enough_words && !fills_template) continue
      matches++
      match_same[matches] = 0
      match_shared[matches] = shared
      match_length[matches] = their_count
      place[matches] = "similar text at " value_at[i] " \"" value_text[i] "\""
    }
    # The best max_places matches, best first.
    found = ""
    split("", shown_already)
    for (shown = 0; shown < max_places && shown < matches; shown++) {
      best = 0
      for (i = 1; i <= matches; i++) {
        is_unshown = !(i in shown_already)
        is_better = best == 0 || is_ranked_above(i, best)
        if (is_unshown && is_better) best = i
      }
      shown_already[best] = 1
      found = found (shown ? ", " : "") place[best]
    }
    if (found != "") printf "%s:%s: %s [%s]\n", $1, $2, text, found
  }
' "$work_dir/added.tsv"

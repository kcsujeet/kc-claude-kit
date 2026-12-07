#!/usr/bin/env bash
# clarity §C12: a function the diff adds whose whole body is one comparison, one property read, or
# one call that passes its own arguments straight through, or plain checks of those kinds joined by
# and/or (`flag && order.paid === true`), and a new source file whose only content
# is such a function, whether the diff adds the file or only touches it. The name only restates the body, so the caller reads the expression inline
# (or names a boolean in its own scope, naming §N2). A function that adds a rule (two or more
# operations, a literal in a calculation, a format, a lookup) is not listed.
#
# Usage: thin-wrappers.sh <diff-file|-> [repo-root]
#   repo-root (default: the current directory) is where a file the diff only touches is read, to see
#   whether it holds nothing but the function; a file not found there is judged by its added lines.
# Scans the lines the diff adds in TS/JS and Ruby code files outside tests and prints
# "path:line: text [thin wrapper: <what the body is>]" for each hit. Recognised forms: a const
# arrow function, a function declaration and a Ruby def, each on one line or as head, one body
# line and a closer on three consecutive added lines. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

usage_suffix=' [repo-root]'
if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" "$usage_suffix"; fi
kc_require_diff_arg "$(basename "$0")" "$1" "$usage_suffix"

repo_root=${2:-.}
new_files=$(kc_added_files "$1" | tr '\n' '|')

# The two helpers both programs use: how many lines of a file count (not blank, comment or import).
common_awk='
  function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
  function significant(text) {
    text = trim(text)
    if (text == "") return 0
    if (text ~ /^(\/\/|\*|\/\*|#)/) return 0
    if (text ~ /^(import|require|require_relative)[ ({]/ || text ~ /^export[ ]+(type[ ]+)?\{.*\}[ ]+from/ || text ~ /^export[ ]+default[ ]+[A-Za-z_$][A-Za-z0-9_$]*;?$/) return 0
    return 1
  }
'

# Lines that count in each changed file as it stands in the repo, so a file the diff only touches is
# known to hold nothing but one function too: `path<TAB>count`.
whole_file_counts=$(kc_changed_files "$1" | while IFS= read -r changed_path; do
  [ -f "$repo_root/$changed_path" ] || continue
  awk -v path="$changed_path" "$common_awk"'
    { counted += significant($0) }
    END { printf "%s\t%d\n", path, counted }
  ' "$repo_root/$changed_path"
done)

# shellcheck disable=SC2016 # awk code in single quotes, not shell expansions
main_awk='
  # "a: T, b = 1" -> "a,b"
  function param_names(raw,    n, parts, i, out, p) {
    raw = trim(raw)
    if (raw == "") return ""
    n = split(raw, parts, ",")
    out = ""
    for (i = 1; i <= n; i++) {
      p = trim(parts[i])
      sub(/[ ]*[:=].*$/, "", p)
      sub(/[?]$/, "", p)
      out = out (i > 1 ? "," : "") p
    }
    return out
  }
  function arg_names(raw,    n, parts, i, out) {
    raw = trim(raw)
    if (raw == "") return ""
    n = split(raw, parts, ",")
    out = ""
    for (i = 1; i <= n; i++) out = out (i > 1 ? "," : "") trim(parts[i])
    return out
  }
  # True when body is two or more plain checks (a comparison, a property read, a name or a literal,
  # each maybe negated or in parentheses) joined by &&, ||, ?? or Ruby and/or: still one expression
  # that names nothing a caller could not read inline.
  function is_plain_checks(body,    joined, n, parts, i, part) {
    joined = body
    if (joined !~ /(&&|\|\||\?\?|[ ]and[ ]|[ ]or[ ])/) return 0
    gsub(/[()]/, " ", joined)
    gsub(/(===|!==|==|!=|<=|>=|&&|\|\||\?\?|[ ]and[ ]|[ ]or[ ]|[ ]<[ ]|[ ]>[ ])/, "\001", joined)
    n = split(joined, parts, "\001")
    for (i = 1; i <= n; i++) {
      part = trim(parts[i])
      while (part ~ /^!/) part = trim(substr(part, 2))
      sub(/^not[ ]+/, "", part)
      if (part ~ ("^(" PATH "|" LIT ")$")) continue
      return 0
    }
    return 1
  }
  # Returns what a one-expression body is when it is a thin one, else "".
  function thin_kind(body, params,    callee, args) {
    body = trim(body)
    sub(/;$/, "", body)
    sub(/^return[ ]+/, "", body)
    sub(/^await[ ]+/, "", body)
    if (body ~ CMP) return "one comparison"
    if (body ~ READ) return "one property read"
    if (is_plain_checks(body)) return "plain reads and checks joined by and, or, ??"
    if (match(body, "^" PATH "\\(")) {
      callee = substr(body, 1, RLENGTH - 1)
      if (substr(body, length(body), 1) == ")") {
        args = substr(body, RLENGTH + 1, length(body) - RLENGTH - 1)
        if (args !~ /[()]/ && arg_names(args) == params) return "a call passing its arguments straight through"
      }
    }
    if (RUBY_CALL && match(body, "^" PATH "[ ]+[^ (]")) {
      callee = body; sub(/[ ].*$/, "", callee)
      args = substr(body, length(callee) + 2)
      if (args !~ /[()]/ && arg_names(args) == params) return "a call passing its arguments straight through"
    }
    return ""
  }
  # Sets head_kind (one | open | ""), head_params, head_body from one source line.
  function parse_head(text, ruby,    rest, m) {
    head_kind = ""; head_params = ""; head_body = ""
    sub(/^[ \t]+/, "", text)
    if (ruby) {
      if (text ~ /^def[ ]+(self\.)?[A-Za-z_][A-Za-z0-9_]*[?!]?[ ]*(\([^)]*\))?[ ]*=[ ]+[^ ]/) {
        rest = text
        sub(/^def[ ]+(self\.)?[A-Za-z_][A-Za-z0-9_]*[?!]?[ ]*/, "", rest)
        if (rest ~ /^\(/) { head_params = rest; sub(/^\(/, "", head_params); sub(/\).*$/, "", head_params); sub(/^\([^)]*\)[ ]*/, "", rest) }
        sub(/^=[ ]+/, "", rest)
        head_params = param_names(head_params); head_body = rest; head_kind = "one"
        return
      }
      if (text ~ /^def[ ]+(self\.)?[A-Za-z_][A-Za-z0-9_]*[?!]?([ ]*\([^)]*\)|[ ]+[^(=]*)?[ ]*$/) {
        rest = text
        sub(/^def[ ]+(self\.)?[A-Za-z_][A-Za-z0-9_]*[?!]?[ ]*/, "", rest)
        sub(/^\(/, "", rest); sub(/\)[ ]*$/, "", rest)
        head_params = param_names(rest); head_kind = "open"
      }
      return
    }
    sub(/^export[ ]+(default[ ]+)?/, "", text)
    if (match(text, /^(const|let)[ ]+[A-Za-z_$][A-Za-z0-9_$]*(:[^=]+)?[ ]*=[ ]*(async[ ]+)?(<[^>]*>)?(\([^()]*\)(:[ ]*[^=]+)?|[A-Za-z_$][A-Za-z0-9_$]*)[ ]*=>[ ]*/)) {
      m = substr(text, 1, RLENGTH); rest = substr(text, RLENGTH + 1)
      sub(/^[^=]*=[ ]*(async[ ]+)?(<[^>]*>)?/, "", m)
      if (m ~ /^\(/) { sub(/^\(/, "", m); sub(/\)[ ]*(:.*)?[ ]*=>[ ]*$/, "", m) } else { sub(/[ ]*=>[ ]*$/, "", m) }
      head_params = param_names(m)
    } else if (match(text, /^(async[ ]+)?function[*]?[ ]+[A-Za-z_$][A-Za-z0-9_$]*(<[^>]*>)?\([^()]*\)(:[ ]*[^{]+)?[ ]*/)) {
      m = substr(text, 1, RLENGTH); rest = substr(text, RLENGTH + 1)
      sub(/^[^(]*\(/, "", m); sub(/\)[ ]*(:.*)?[ ]*$/, "", m)
      head_params = param_names(m)
    } else return
    rest = trim(rest)
    if (rest == "{") { head_kind = "open"; return }
    if (rest ~ /^\{[ ]*(return[ ]+)?[^{}]*[ ]*\}[;]?$/) { sub(/^\{[ ]*/, "", rest); sub(/[ ]*\}[;]?$/, "", rest); head_body = rest; head_kind = "one"; return }
    if (rest ~ /^\{/) return
    head_body = rest; head_kind = "one"
  }
  function is_closer(text, ruby) {
    text = trim(text)
    if (ruby) return text == "end"
    return text ~ /^\}[;)]*$/
  }
  BEGIN {
    PATH = "!?[A-Za-z_$@][A-Za-z0-9_$]*[?!]?(\\??\\.[A-Za-z_$][A-Za-z0-9_$]*[?!]?|\\[[A-Za-z0-9_\047\"]+\\])*"
    LIT = "-?[0-9][0-9.]*|\047[^\047]*\047|\"[^\"]*\"|:[A-Za-z_]+"
    CMP = "^" PATH "[ ]*(===|!==|==|!=|<=|>=|<|>)[ ]*(" PATH "|" LIT ")$"
    READ = "^!?[A-Za-z_$@][A-Za-z0-9_$]*[?!]?(\\??\\.[A-Za-z_$][A-Za-z0-9_$]*[?!]?|\\[[A-Za-z0-9_\047\"]+\\])+$"
    nfiles = split(ENVIRON["KC_NEW_FILES"], nf_list, "|")
    for (i = 1; i <= nfiles; i++) if (nf_list[i] != "") is_new[nf_list[i]] = 1
    nwhole = split(ENVIRON["KC_WHOLE"], whole_lines, "\n")
    for (i = 1; i <= nwhole; i++) {
      split(whole_lines[i], whole_fields, "\t")
      if (whole_fields[1] != "") whole_count[whole_fields[1]] = whole_fields[2] + 0
    }
  }
  $1 ~ ENVIRON["KC_TESTS"] { next }
  $1 !~ /\.(ts|tsx|js|jsx|mjs|cjs|rb)$/ { next }
  {
    text = $0; sub(/^[^\t]*\t[^\t]*\t/, "", text)
    if (!($1 in count)) { order[++nfile] = $1; count[$1] = 0 }
    count[$1]++
    ln[$1, count[$1]] = $2
    tx[$1, count[$1]] = text
  }
  END {
    for (f = 1; f <= nfile; f++) {
      path = order[f]; total = count[path]
      ruby = (path ~ /\.rb$/); RUBY_CALL = ruby
      sig = 0
      for (i = 1; i <= total; i++) sig += significant(tx[path, i])
      for (i = 1; i <= total; i++) {
        parse_head(tx[path, i], ruby)
        if (head_kind == "") continue
        span = 1; body = head_body
        # An arrow whose body starts on the next line: `=> ` at the end of the head, body below.
        if (head_kind == "one" && trim(body) == "") {
          if (i + 1 > total || ln[path, i + 1] != ln[path, i] + 1) continue
          body = tx[path, i + 1]; span = 2
        }
        if (head_kind == "open") {
          if (i + 2 > total || ln[path, i + 1] != ln[path, i] + 1 || ln[path, i + 2] != ln[path, i] + 2) continue
          if (!is_closer(tx[path, i + 2], ruby)) continue
          body = tx[path, i + 1]; span = 3
        }
        kind = thin_kind(body, head_params)
        if (kind == "") continue
        note = "thin wrapper: " kind
        file_total = (path in whole_count) ? whole_count[path] : ((path in is_new) ? sig : -1)
        if (file_total == span) note = note "; the file holds only this function"
        printf "%s:%s: %s [%s]\n", path, ln[path, i], tx[path, i], note
      }
    }
  }
'

kc_added_lines "$1" | KC_TESTS=$KC_TEST_PATHS KC_NEW_FILES=$new_files KC_WHOLE=$whole_file_counts awk -F '\t' "$common_awk$main_awk"

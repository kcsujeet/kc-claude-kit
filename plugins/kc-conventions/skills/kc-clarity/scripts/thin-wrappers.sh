#!/usr/bin/env bash
# clarity §C12: a function the diff adds whose whole body is one comparison, one property read, or
# one call that passes its own arguments straight through, and a new source file whose only content
# is such a function. The name only restates the body, so the caller reads the expression inline
# (or names a boolean in its own scope, naming §N2). A function that adds a rule (two or more
# operations, a literal in a calculation, a format, a lookup) is not listed.
#
# Usage: thin-wrappers.sh <diff-file|->
# Scans the lines the diff adds in TS/JS and Ruby code files outside tests and prints
# "path:line: text [thin wrapper: <what the body is>]" for each hit. Recognised forms: a const
# arrow function, a function declaration and a Ruby def, each on one line or as head, one body
# line and a closer on three consecutive added lines. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

new_files=$(kc_added_files "$1" | tr '\n' '|')

kc_added_lines "$1" | KC_TESTS=$KC_TEST_PATHS KC_NEW_FILES=$new_files awk -F '\t' '
  function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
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
  # Returns what a one-expression body is when it is a thin one, else "".
  function thin_kind(body, params,    callee, args) {
    body = trim(body)
    sub(/;$/, "", body)
    sub(/^return[ ]+/, "", body)
    sub(/^await[ ]+/, "", body)
    if (body ~ CMP) return "one comparison"
    if (body ~ READ) return "one property read"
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
  function significant(text) {
    text = trim(text)
    if (text == "") return 0
    if (text ~ /^(\/\/|\*|\/\*|#)/) return 0
    if (text ~ /^(import|require|require_relative)[ ({]/ || text ~ /^export[ ]+(type[ ]+)?\{.*\}[ ]+from/ || text ~ /^export[ ]+default[ ]+[A-Za-z_$][A-Za-z0-9_$]*;?$/) return 0
    return 1
  }
  BEGIN {
    PATH = "!?[A-Za-z_$@][A-Za-z0-9_$]*[?!]?(\\??\\.[A-Za-z_$][A-Za-z0-9_$]*[?!]?|\\[[A-Za-z0-9_\047\"]+\\])*"
    LIT = "-?[0-9][0-9.]*|\047[^\047]*\047|\"[^\"]*\"|:[A-Za-z_]+"
    CMP = "^" PATH "[ ]*(===|!==|==|!=|<=|>=|<|>)[ ]*(" PATH "|" LIT ")$"
    READ = "^!?[A-Za-z_$@][A-Za-z0-9_$]*[?!]?(\\??\\.[A-Za-z_$][A-Za-z0-9_$]*[?!]?|\\[[A-Za-z0-9_\047\"]+\\])+$"
    nfiles = split(ENVIRON["KC_NEW_FILES"], nf_list, "|")
    for (i = 1; i <= nfiles; i++) if (nf_list[i] != "") is_new[nf_list[i]] = 1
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
        if (head_kind == "open") {
          if (i + 2 > total || ln[path, i + 1] != ln[path, i] + 1 || ln[path, i + 2] != ln[path, i] + 2) continue
          if (!is_closer(tx[path, i + 2], ruby)) continue
          body = tx[path, i + 1]; span = 3
        }
        kind = thin_kind(body, head_params)
        if (kind == "") continue
        note = "thin wrapper: " kind
        if ((path in is_new) && sig == span) note = note "; the file holds only this function"
        printf "%s:%s: %s [%s]\n", path, ln[path, i], tx[path, i], note
      }
    }
  }
'

#!/usr/bin/env bash
# structure §S15: an export of a .tsx/.jsx file that is not a component: a function or constant named
# in camelCase (a helper or a hook), an UPPER_SNAKE constant, a PascalCase value that is not a
# component, or an enum. A component file exports components (and their prop types) only; every other
# export moves to the unit's own hook, utils, constants or types file. Types and interfaces,
# \`export default\`, re-exports, test and story files and framework route files (page, layout,
# loading, error, route, template, not-found), whose exports the framework dictates, are not listed.
#
# Usage: component-file-exports.sh <diff-file|->
# Scans only the lines the diff adds and prints \`path:line: text\` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

kc_added_lines "$1" | KC_TESTS=$KC_TEST_PATHS awk -F '\t' '
  $1 !~ /\.(tsx|jsx)$/ { next }
  $1 ~ ENVIRON["KC_TESTS"] { next }
  $1 ~ /\.(stories|story)\./ { next }
  $1 ~ /(^|\/)(page|layout|loading|error|global-error|not-found|template|route|default)\.(tsx|jsx)$/ { next }
  {
    text = $0
    sub(/^[^\t]*\t[^\t]*\t/, "", text)
    if (text !~ /^export[ ]+/) next
    if (text ~ /^export[ ]+(default|type|interface|\*|\{)/) next
    rest = text
    sub(/^export[ ]+(declare[ ]+)?/, "", rest)
    flagged = 0
    if (rest ~ /^(async[ ]+)?function[*]?[ ]+[a-z_$]/) flagged = 1
    else if (rest ~ /^(const|let|var)[ ]+[a-z_$][A-Za-z0-9_$]*/) flagged = 1
    else if (rest ~ /^(const|let|var)[ ]+[A-Z][A-Z0-9_]*[ ]*[=:]/) flagged = 1
    else if (rest ~ /^(const[ ]+)?enum[ ]+/) flagged = 1
    else if (rest ~ /^(const|let|var)[ ]+[A-Z][A-Za-z0-9_$]*/) {
      value = rest
      if (!match(value, /=[ ]*/)) next
      value = substr(value, RSTART + RLENGTH)
      if (value == "") next
      if (value !~ /^(async[ ]+)?(\(|[A-Za-z_$][A-Za-z0-9_$]*[ ]*=>|function|React\.|memo\(|forwardRef\(|lazy\(|styled|observer\(|connect\(|with[A-Z]|<)/) flagged = 1
    }
    if (flagged) printf "%s:%s: %s\n", $1, $2, text
  }
'

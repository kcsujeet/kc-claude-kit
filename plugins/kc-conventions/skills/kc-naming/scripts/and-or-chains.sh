#!/usr/bin/env bash
# naming §N2: every added line holding a \`&&\` or \`||\`, so each boolean chain gets its operands read, plus
# every line that tests a field against a constant inside a larger expression: as the test of a
# ternary (\`x.status === 'paid' ? a : b\`) or as a direct call argument (\`setActive(tab !== 'home')\`).
# Each of those hides a rule in a comparison and gets its own named boolean in that scope. A chain split
# one clause per line yields one hit per line. A comparison that is the whole test of an \`if\` or
# \`while\`, or the whole body of a callback, is not listed.
#
# Usage: and-or-chains.sh <diff-file|->
# Scans only the lines the diff adds and prints \`path:line: text\` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

comparison='(===|!==|[^=!<>]==|!=)[ ]*'
quote="'"
constant="(${quote}[^${quote}]*${quote}|\"[^\"]*\"|-?[0-9][0-9.]*|[A-Z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)*|true|false|null|nil|undefined|:[a-z_]+)"
operand='[A-Za-z_$@][A-Za-z0-9_$]*[?!]?(\??\.[A-Za-z_$][A-Za-z0-9_$]*[?!]?)*'
ternary_test="${comparison}${constant}[ ]*\)?[ ]+\?[ ]"
call_argument="[A-Za-z0-9_]\(([^()]*,[ ]*)?${operand}[ ]*${comparison}${constant}"
kc_sweep "$1" "&&|[|][|]|$ternary_test|$call_argument"

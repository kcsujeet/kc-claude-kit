#!/usr/bin/env bash
# kc-reviewer:skeptic's list of what to question, and the check of its SKEPTIC: block (§SK1, §SK4).
#
# Usage: skeptic-units.sh list <diff-file|-> [repo-root]
#   Prints one unit per line, built for recall (a loose match costs one `keep:` line, a miss costs the
#   question never asked):
#     new file <path>                      every file the diff adds, tests and config included
#     new <kind> <path>:<line> <name>      every unit an added line declares: function, hook, component,
#                                          constant, type, class, job, test, config key (a key only in an
#                                          existing config file; a new config file is one unit)
#     grew <path>:<line>                   an existing props or options type that gained a member, or an
#                                          existing function that gained a parameter (unit-surface-growth.sh)
#     touched <path>                       an existing file the diff changes or a new line imports
#                                          (touched-units.sh)
#
# Usage: skeptic-units.sh check <skeptic-block-file> <diff-file> [repo-root]
#   Exits 0 when the block has, for every listed unit, a line `- <unit>: keep: <reason, three or more
#   words>` or `- <unit>: finding: <the finding>`; otherwise prints each unit with no such line and
#   exits 1. A reason of one or two words says the unit was not questioned.
#
# Exits 2 on a usage error. Portable to bash 3.2 and BSD awk.
set -euo pipefail

script_name=$(basename "$0")
script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$script_dir/lib/kit-path.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-handbook)/scripts/lib/diff-lines.sh"

readonly CONFIG_PATHS='\.(json|ya?ml|toml|ini|env)$|(^|/)\.env[^/]*$'
readonly LOCK_PATHS='(^|/)(package-lock\.json|yarn\.lock|pnpm-lock\.yaml|Gemfile\.lock|composer\.lock|Cargo\.lock)$'
readonly MIN_ANSWER_WORDS=3
# Reasons that say nothing: an answer left with under three words once these are removed does not count.
readonly STOCK_PHRASES='used by several callers|used by many callers|used in several places|used in many places|holds shared knowledge|shared knowledge|for future use|might be needed later|may be needed later|just in case|reusable|nothing found|no results|none found|not found|it is needed|is needed'

usage() {
  echo "usage: $script_name list <diff-file|-> [repo-root]" >&2
  echo "       $script_name check <skeptic-block-file> <diff-file> [repo-root]" >&2
  echo "       $script_name check-simplicity <topic-block-file> <diff-file> [repo-root]" >&2
  exit 2
}

# Prints `new <kind> <path>:<line> <name>` for each declaration an added line of a code or test file makes,
# and for each key an added line of an existing config file sets. $1 the diff copy, $2 the new files.
list_declared_units() {
  kc_added_lines "$1" | awk -F '\t' -v new_files="$2" -v code_paths="$KC_CODE_PATHS" -v test_paths="$KC_TEST_PATHS" \
    -v config_paths="$CONFIG_PATHS" -v lock_paths="$LOCK_PATHS" '
    BEGIN { while ((getline name < new_files) > 0) is_new[name] = 1 }
    function emit(kind, name) { printf "new %s %s:%s %s\n", kind, path, line, name }
    # The name after the first match of <prefix> in text, up to a character a name cannot hold.
    function get_name_after(text, prefix,   rest) {
      if (!match(text, prefix)) return ""
      rest = substr(text, RSTART + RLENGTH)
      sub(/[^A-Za-z0-9_$?!.]+.*$/, "", rest)
      return rest
    }
    function get_js_kind(name, text) {
      if (name ~ /^use[A-Z]/) return "hook"
      if (name ~ /^[A-Z][A-Z0-9_]+$/) return "constant"
      if (text ~ /=>|function/ || text ~ /^(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?function/) {
        if (name ~ /^[A-Z]/ && path ~ /\.(tsx|jsx)$/) return "component"
        return "function"
      }
      return "constant"
    }
    {
      path = $1; line = $2; text = $3
      is_test = path ~ test_paths
      if (path ~ code_paths) {
        if (is_test && match(text, /^[ \t]*(it|test|describe|context|specify)[ \t]*\(?[ \t]*["\047`]/)) {
          name = substr(text, RSTART + RLENGTH); sub(/["\047`].*$/, "", name); emit("test", name); next
        }
        if (path ~ /\.(js|jsx|ts|tsx|mjs|cjs)$/) {
          if ((name = get_name_after(text, "^(export[ \t]+)?(default[ \t]+)?(async[ \t]+)?function\\*?[ \t]+")) != "") { emit(get_js_kind(name, text), name); next }
          if ((name = get_name_after(text, "^(export[ \t]+)?(const|let|var)[ \t]+")) != "") { emit(get_js_kind(name, text), name); next }
          if ((name = get_name_after(text, "^(export[ \t]+)?(default[ \t]+)?(abstract[ \t]+)?class[ \t]+")) != "") { emit("class", name); next }
          if ((name = get_name_after(text, "^(export[ \t]+)?(declare[ \t]+)?(interface|type|enum)[ \t]+")) != "") { emit("type", name); next }
        } else if (path ~ /\.rb$/) {
          if ((name = get_name_after(text, "^[ \t]*def[ \t]+(self\\.)?")) != "") { emit(is_test ? "test" : "function", name); next }
          if ((name = get_name_after(text, "^[ \t]*class[ \t]+")) != "") {
            is_job = name ~ /(Job|Worker)$/ || path ~ /(^|\/)(jobs|workers)\//
            emit(is_job ? "job" : "class", name); next
          }
          if ((name = get_name_after(text, "^[ \t]*")) ~ /^[A-Z][A-Z0-9_]*$/ && text ~ /^[ \t]*[A-Z][A-Z0-9_]*[ \t]*=[^=]/) { emit("constant", name); next }
        } else if (path ~ /\.py$/) {
          if ((name = get_name_after(text, "^[ \t]*(async[ \t]+)?def[ \t]+")) != "") {
            is_test_function = is_test || name ~ /^test_/
            emit(is_test_function ? "test" : "function", name); next
          }
          if ((name = get_name_after(text, "^class[ \t]+")) != "") { emit("class", name); next }
          if (text ~ /^[A-Z][A-Z0-9_]*[ \t]*=[^=]/) { name = text; sub(/[ \t]*=.*$/, "", name); emit("constant", name); next }
        } else if (path ~ /\.go$/) {
          if ((name = get_name_after(text, "^func[ \t]+(\\([^)]*\\)[ \t]*)?")) != "") { emit("function", name); next }
        } else if (path ~ /\.(sh|bash)$/) {
          if (text ~ /^[A-Za-z_][A-Za-z0-9_]*[ \t]*\(\)/) { name = text; sub(/[ \t]*\(\).*$/, "", name); emit("function", name); next }
          if ((name = get_name_after(text, "^readonly[ \t]+")) != "") { emit("constant", name); next }
        } else if ((name = get_name_after(text, "^[ \t]*(public[ \t]+|private[ \t]+|protected[ \t]+|static[ \t]+|func[ \t]+|fun[ \t]+|fn[ \t]+|pub[ \t]+)+")) != "" && text ~ /\(/) {
          emit("function", name); next
        }
      } else if (path ~ config_paths && path !~ lock_paths && !(path in is_new)) {
        if (match(text, /^[ \t]*"[^"]+"[ \t]*:/)) { name = substr(text, RSTART, RLENGTH); sub(/^[ \t]*"/, "", name); sub(/"[ \t]*:$/, "", name); emit("config", name); next }
        if (match(text, /^[ \t]*[A-Za-z0-9_.-]+[ \t]*[:=]/)) { name = substr(text, RSTART, RLENGTH); sub(/^[ \t]*/, "", name); sub(/[ \t]*[:=]$/, "", name); emit("config", name); next }
      }
    }'
}

list_units() {
  local diff_arg=$1 repo_root=${2:-.} work_dir diff_copy
  work_dir=$(kc_make_work_dir "$diff_arg")
  # shellcheck disable=SC2064 # the folder is fixed now
  trap "rm -rf '$work_dir'" EXIT
  diff_copy=$work_dir/review.diff
  cat "$diff_arg" > "$diff_copy"
  kc_added_files "$diff_copy" > "$work_dir/new-files.txt"
  sed 's/^/new file /' "$work_dir/new-files.txt"
  list_declared_units "$diff_copy" "$work_dir/new-files.txt"
  bash "$script_dir/unit-surface-growth.sh" "$diff_copy" "$repo_root" | sed -E 's/^([^:]+:[0-9]+):.*$/grew \1/'
  bash "$script_dir/touched-units.sh" "$diff_copy" "$repo_root" | grep -vxF -f "$work_dir/new-files.txt" | sed 's/^/touched /' || true
  bash "$script_dir/orphan-units.sh" "$diff_copy" "$repo_root" || true
}

# check_units_block <skeptic|simplicity> <block-file> <diff-file> [repo-root]: exits 0 when the block answers every
# listed unit with the answers its kind asks (skeptic: needed, exists, home, scale, shared owner; simplicity:
# simplest, one caller, built-in), each of three or more words that are not a stock reason, and (skeptic) opens
# with a plain-words JOB: and a WHEEL: of searches with a verdict each; otherwise prints each problem, exits 1.
check_units_block() {
  local mode=$1 block_file=$2 units_file problems
  [ -r "$block_file" ] || { echo "$script_name: no block $block_file" >&2; exit 2; }
  units_file=$(mktemp)
  # shellcheck disable=SC2064 # the file is fixed now
  trap "rm -f '$units_file'" EXIT
  list_units "$3" "${4:-.}" > "$units_file"
  problems=$(awk -v units_path="$units_file" -v mode="$mode" -v min_words="$MIN_ANSWER_WORDS" -v stock="$STOCK_PHRASES" '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function count_words(s) { s = trim(s); if (s == "") return 0; return split(s, scratch, /[ \t]+/) }
    function strip_stock(s,   i) { s = tolower(s); for (i = 1; i <= stock_count; i++) gsub(stocks[i], "", s); return s }
    # The answer to <label> in a reason written "label: answer; label: answer", or the marker when it has none.
    function get_answer(reason, label,   rest) {
      if (!match(reason, "(^|; )" label ": ")) return "\001"
      rest = substr(reason, RSTART + RLENGTH)
      if (match(rest, /; (needed|exists|home|scale|shared owner|simplest|one caller|built-in): /)) rest = substr(rest, 1, RSTART - 1)
      return trim(rest)
    }
    function get_answer_problem(label, answer,   needs_search_count) {
      if (answer == "\001") return "no " label ": answer"
      if (count_words(strip_stock(answer)) < min_words) return label ": answer is under " min_words " real words or a stock reason (used by several callers, shared knowledge)"
      needs_search_count = (label == "exists" || label == "built-in")
      if (needs_search_count && answer !~ /[0-9]/) return label ": name what was searched and its hit count"
      return ""
    }
    function get_required_labels(unit) {
      if (mode == "simplicity") return "simplest|one caller|built-in"
      if (unit ~ /^new file /) return "needed|exists|home|scale"
      if (unit ~ /^new /) return "needed|exists"
      if (unit ~ /^(grew|touched) /) return "shared owner"
      return "needed"
    }
    function get_reason_problem(unit, reason,   labels, count, i, found) {
      count = split(get_required_labels(unit), labels, "|")
      for (i = 1; i <= count; i++) { found = get_answer_problem(labels[i], get_answer(reason, labels[i])); if (found != "") return found }
      return ""
    }
    function get_job_problem(text,   plain) {
      plain = trim(text)
      if (count_words(plain) < 5) return "JOB: say what the whole diff does in plain words (five or more)"
      if (plain ~ /\x60|[a-z][A-Z]|[A-Za-z]_[A-Za-z]|[A-Za-z]\(\)|[A-Za-z]+\.(rb|py|js|jsx|ts|tsx|go|java|kt|json|ya?ml|sh|erb)([^A-Za-z]|$)|[A-Za-z]\/[A-Za-z]/) return "JOB: plain words only, no code identifiers, file names or paths"
      return ""
    }
    BEGIN { stock_count = split(stock, stocks, "|") }
    FILENAME == units_path { if ($0 != "") units[++unit_count] = $0; next }
    /^JOB:/ { has_job = 1; job_text = substr($0, 5); section = "JOB"; next }
    /^[A-Z][A-Z ]*:[ \t]*$/ { section = $0; sub(/:.*$/, "", section); if (section == "WHEEL") has_wheel = 1; next }
    section == "WHEEL" && /^[ \t]*- / { wheel[++wheel_count] = $0 }
    section == "FINDINGS" { findings = findings "\n" $0 }
    /^[ \t]*- / {
      entry = $0; sub(/^[ \t]*- /, "", entry)
      for (i = 1; i <= unit_count; i++) {
        if (index(entry, units[i]) != 1) continue
        rest = substr(entry, length(units[i]) + 1)
        is_finding = (index(rest, ": finding:") == 1 && trim(substr(rest, 11)) != "")
        if (mode == "skeptic" && is_finding) { answered[i] = 1; continue }
        if (mode == "skeptic" && index(rest, ": keep: ") == 1) reason = substr(rest, 9)
        else if (mode == "simplicity" && index(rest, ": ") == 1) reason = substr(rest, 3)
        else continue
        issue = get_reason_problem(units[i], reason)
        if (issue == "") answered[i] = 1; else why[i] = issue
      }
    }
    END {
      for (i = 1; i <= unit_count; i++) if (!(i in answered)) print "unit: " units[i] ": " ((i in why) ? why[i] : "no line (keep: or finding:)")
      if (mode != "skeptic") exit
      if (!has_job) print "JOB: missing (what the whole diff does, in plain words, from the code only)"
      else if ((issue = get_job_problem(job_text)) != "") print issue
      if (!has_wheel || wheel_count == 0) print "WHEEL: missing (does something in the repo or its libraries already do this job? list what was searched)"
      for (i = 1; i <= wheel_count; i++) {
        line = wheel[i]; sub(/^[ \t]*- /, "", line)
        if (line !~ /^searched .+: .+/) { print "WHEEL: a line must read - searched <what>: <hits and verdict>: " line; continue }
        answer = line; sub(/^searched [^:]+: /, "", answer)
        if (answer !~ /[0-9]/ || count_words(strip_stock(answer)) < min_words) { print "WHEEL: " line ": say the hit count and a verdict per hit (three or more real words)"; continue }
        if (match(answer, /reuse[ :]+[^ ,;]+/)) {
          path = substr(answer, RSTART, RLENGTH); sub(/^reuse[ :]+/, "", path)
          if (index(findings, path) == 0 || findings !~ /reuse/) print "WHEEL: " path " is a real hit, so FINDINGS needs a reuse finding naming it"
        }
      }
    }' "$units_file" "$block_file")
  if [ -n "$problems" ]; then
    echo "$script_name: the $mode block is not answered:"
    printf '%s\n' "$problems" | sed 's/^/  /'
    exit 1
  fi
  echo "$mode: $(grep -c . "$units_file" || true) unit(s), each answered"
}

[ "$#" -ge 2 ] || usage
case "$1" in
  list) [ "$#" -le 3 ] || usage; kc_require_diff_arg "$script_name list" "$2" " [repo-root]"; list_units "$2" "${3:-.}" ;;
  check) [ "$#" -ge 3 ] && [ "$#" -le 4 ] || usage; kc_require_diff_arg "$script_name check <block>" "$3" " [repo-root]"; check_units_block skeptic "$2" "$3" "${4:-.}" ;;
  check-simplicity) [ "$#" -ge 3 ] && [ "$#" -le 4 ] || usage; kc_require_diff_arg "$script_name check-simplicity <block>" "$3" " [repo-root]"; check_units_block simplicity "$2" "$3" "${4:-.}" ;;
  *) usage ;;
esac

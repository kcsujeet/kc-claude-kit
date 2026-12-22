#!/usr/bin/env bash
# kc-reviewer:skeptic's list of what to question (§SK1).
#
# Usage: skeptic-units.sh list <diff-file|-> [repo-root]
#   Prints one unit per line, built for recall (a loose match costs one look, a miss costs the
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
usage() {
  echo "usage: $script_name list <diff-file|-> [repo-root]" >&2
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

case "$1" in
  list) [ "$#" -le 3 ] || usage; kc_require_diff_arg "$script_name list" "$2" " [repo-root]"; list_units "$2" "${3:-.}" ;;
  *) usage ;;
esac

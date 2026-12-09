#!/usr/bin/env bash
# PreToolUse guard (kc-engineer:shape-the-change): denies a write to a non-test source file on a branch whose
# shape file ($(git rev-parse --git-path kc-shape)/<branch>.md) is missing, or holds neither the person's
# approval line (`- [x] §SH17 approval: "<their words>"`) nor a first line starting with `trivial:`.
# It checks only that the plan exists and was approved; check-shape.sh grades the plan once, before approval.
# Reads the Edit, Write and MultiEdit tools, and best effort the text of a Bash command or REPL
# script (redirects, tee, sed -i, cp, mv, install, rsync, write( and edit( calls), never what a
# script it starts writes. Never denies the default branch, a detached head, a path outside a
# checkout, a test file or a file that is neither source nor design (a skill, a skill's references or scripts,
# a hook or script, the architecture doc). Without jq it allows. Prints the deny JSON or nothing.
set -u

readonly SOURCE_EXTENSIONS='(ts|tsx|js|jsx|mjs|cjs|rb|py|swift|go|java|kt|php|cs|rs)'
readonly TEST_PATH_PATTERN='(^|/)(tests?|specs?|__tests__|__mocks__|e2e|fixtures|testdata)/|\.(test|spec)\.[a-z]+$|_(test|spec)\.[a-z]+$|(^|/)test_[^/]*\.py$|(Test|Tests|Spec)\.(java|kt|swift|cs)$'
# Design files: a change to one is a design change, so it needs its shape too.
readonly DESIGN_PATH_PATTERN='(^|/)skills/.+/SKILL\.md$|(^|/)skills/[^/]+/(references|scripts)/|(^|/)hooks/[^/]+\.(sh|json)$|(^|/)scripts/.+\.sh$|(^|/)docs/architecture'
readonly DEFAULT_BRANCHES='^(main|master|develop|trunk)$'

hook_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../scripts/lib/kit-path.sh
. "$hook_dir/../scripts/lib/kit-path.sh"

# Prints the value of a jq path in the hook payload, empty when absent.
get_field() {
  printf '%s' "$1" | jq -r "$2 // empty" 2>/dev/null
}

# Prints the quoted source paths a REPL script names when it writes with write(, edit( or a fs write.
get_repl_write_targets() {
  local code=$1 quote_chars backtick
  backtick=$(printf '\140') # a literal backtick would end this file's own quoting
  quote_chars="\"'$backtick"
  printf '%s' "$code" | grep -Eq '(^|[^A-Za-z0-9_.])(write|edit)\(|writeFile|appendFile' || return 0
  printf '%s' "$code" | grep -oE "[${quote_chars}][^${quote_chars}[:space:]]+\.${SOURCE_EXTENSIONS}[${quote_chars}]" | tr -d "${quote_chars}"
}

escape_json() {
  local text=$1
  text=${text//\\/\\\\}
  text=${text//\"/\\\"}
  text=${text//$'\t'/ }
  printf '%s' "$text" | awk 'BEGIN { ORS = "" } { if (NR > 1) print "\\n"; print }'
}

# Prints the nearest existing folder of a path, to run git from.
get_existing_folder() {
  local folder
  folder=$(dirname "$1")
  while [ ! -d "$folder" ] && [ "$folder" != / ] && [ "$folder" != . ]; do folder=$(dirname "$folder"); done
  printf '%s\n' "$folder"
}

# Prints the shape file the branch of the path's checkout needs; prints nothing when none is
# needed: no checkout, a detached head, or the default branch.
get_required_shape_file() {
  local folder branch default_ref
  folder=$(get_existing_folder "$1")
  [ -d "$folder" ] || return 0
  git -C "$folder" rev-parse --show-toplevel >/dev/null 2>&1 || return 0
  branch=$(git -C "$folder" symbolic-ref --quiet --short HEAD 2>/dev/null) || return 0
  [[ "$branch" =~ $DEFAULT_BRANCHES ]] && return 0
  default_ref=$(git -C "$folder" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
  [ "$branch" = "${default_ref#origin/}" ] && return 0
  (cd "$folder" && git rev-parse --path-format=absolute --git-path "kc-shape/$branch.md" 2>/dev/null)
}

# Succeeds when the shape file starts with a trivial: line or holds a ticked approval line with quoted words.
has_approval() {
  head -n 1 "$1" | grep -Eiq '^trivial:' && return 0
  grep -Eq '^[[:space:]]*- \[[xX]\] §SH17 approval: "[^"]*[^"[:space:]][^"]*"' "$1"
}

# Reads the payload, collects the files it writes and prints the deny JSON for the first source,
# non-test path whose branch has no valid shape file.
handle_shape_hook() {
  local hook_input tool_name dir shell_command target path shape_file problems escaped_path escaped_shape_file escaped_problems targets=''
  command -v jq >/dev/null 2>&1 || exit 0
  hook_input=$(cat)
  tool_name=$(get_field "$hook_input" '.tool_name')
  dir=$(get_field "$hook_input" '.cwd')
  [ -n "$dir" ] || dir=$PWD
  case "$tool_name" in
    Edit | Write | MultiEdit)
      target=$(get_field "$hook_input" '.tool_input.file_path')
      [ -n "$target" ] && targets=$target
      ;;
    Bash)
      # Only Bash needs the shell reader: without it Bash goes unread and Edit and Write stay held.
      # shellcheck source=/dev/null
      . "$(kit_plugin_root kc-handbook)/scripts/lib/shell-write-targets.sh" 2>/dev/null || exit 0
      shell_command=$(get_field "$hook_input" '.tool_input.command')
      dir=$(get_shell_command_dir "$shell_command" "$dir")
      targets=$(get_shell_write_targets "$shell_command")
      ;;
    REPL) targets=$(get_repl_write_targets "$(get_field "$hook_input" '.tool_input.code')") ;;
    *) exit 0 ;;
  esac
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    [[ "$path" =~ \.${SOURCE_EXTENSIONS}$ ]] || printf '%s' "$path" | grep -Eq "$DESIGN_PATH_PATTERN" || continue
    printf '%s' "$path" | grep -Eq "$TEST_PATH_PATTERN" && continue
    case "$path" in /*) ;; \~/*) path=$HOME/${path#\~/} ;; *) path=$dir/$path ;; esac
    shape_file=$(get_required_shape_file "$path")
    [ -n "$shape_file" ] || continue
    if [ ! -f "$shape_file" ]; then
      problems="no shape file at $shape_file"
    elif has_approval "$shape_file"; then
      continue
    else
      problems="no approval line (- [x] §SH17 approval: \"<the persons words>\") and no first line starting with trivial:"
    fi
    escaped_path=$(escape_json "$path")
    escaped_shape_file=$(escape_json "$shape_file")
    escaped_problems=$(escape_json "$problems")
    printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"Blocked by the kc-engineer plugin: this writes source or design code (%s) on a branch whose shape is not written down. Write the shape file (%s) with kc-engineer:shape-the-change and add the persons approval words on its §SH17 line; or, for a change with no new storage, no new unit and no behaviour move, make its first line one that starts with trivial: and says so. Test files are never blocked. Problems:\\n%s"}}\n' \
      "$escaped_path" "$escaped_shape_file" "$escaped_problems"
    exit 0
  done <<< "$targets"
  exit 0
}

handle_shape_hook

# shellcheck shell=bash
# The path:line location a verdict cites, and the locations a diff adds. Sourced, never executed: shared by
# verify-topic-blocks.sh and review-recall.sh so both read a verdict and a diff the same way.

# shellcheck source=kit-path.sh
. "${BASH_SOURCE[0]%/*}/kit-path.sh"

# A cited location: path:line or path:Lline, the path with an extension or a folder.
# shellcheck disable=SC2034  # read by the scripts that source this file
readonly LOCATION_PATTERN='([A-Za-z0-9_./-]+\.[A-Za-z0-9]+|[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)+):L?[0-9]+'
# The same pattern with its backslashes doubled, for awk -v (awk reads escapes in a -v value once).
# shellcheck disable=SC2034
readonly LOCATION_PATTERN_FOR_AWK=${LOCATION_PATTERN//\\/\\\\}

# list_added_locations <diff>: prints path:line (new-file numbering) of every line the diff adds, from
# kc-handbook's kc_added_lines.
list_added_locations() {
  local handbook_root
  [ -r "$1" ] || { echo "location.sh: cannot read the diff $1" >&2; return 2; }
  handbook_root=$(kit_plugin_root kc-handbook) || { echo "location.sh: kc-handbook not found beside this plugin" >&2; return 2; }
  # shellcheck source=/dev/null
  . "$handbook_root/scripts/lib/diff-lines.sh"
  kc_added_lines "$1" | awk -F '\t' '{ print $1 ":" $2 }'
}

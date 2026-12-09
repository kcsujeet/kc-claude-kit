#!/usr/bin/env bash
# clarity §C16: added lines in UI code (styles, components, markup) holding a raw style value the app's
# theme should give: a hex, rgb or hsl colour, or a font size in px or a bare number. A new screen that
# hard-codes `#6b7280` or `font-size: 13px` drifts from its sibling screens, which read the same values
# from tokens. Skipped: comment lines, test files, and files whose path names them as the theme
# (theme, tokens, palette, colors, variables), where raw values belong. Built for recall: each hit gets
# a verdict (the token it should use, or why no token fits).
#
# Usage: raw-style-values.sh <diff-file|->
# Scans only the lines the diff adds and prints `path:line: text` per hit.
# Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../../scripts/lib/diff-lines.sh
. "$script_dir/../../../scripts/lib/diff-lines.sh"

if [ "$#" -ne 1 ]; then kc_require_diff_arg "$(basename "$0")" ""; fi
kc_require_diff_arg "$(basename "$0")" "$1"

# Written out, not as {n} intervals, for awks without them.
hex='[0-9a-fA-F]'
hex_colour="(^|[^A-Za-z0-9_&#])#($hex$hex$hex$hex$hex$hex$hex$hex|$hex$hex$hex$hex$hex$hex|$hex$hex$hex$hex|$hex$hex$hex)([^A-Za-z0-9_]|\$)"
function_colour='(^|[^A-Za-z0-9_-])(rgba?|hsla?)\([[:space:]]*[0-9]'
font_size="(font-size|fontSize)[[:space:]\"']*[:=][[:space:]{\"'\`]*[0-9.]+(px)?([^A-Za-z0-9%.]|\$)"
comment_line='^[[:space:]]*(//|#|\*|/\*|<!--)'
ui_paths='\.(css|scss|sass|less|styl|tsx|jsx|ts|js|vue|svelte|html|erb|swift|kt|dart)$'
theme_paths='(^|/)[^/]*(theme|tokens?|palette|colou?rs|variables)[^/]*(/|$)'

kc_added_lines "$1" |
  KC_TEST=$KC_TEST_PATHS KC_UI=$ui_paths KC_THEME=$theme_paths awk -F '\t' '$1 ~ ENVIRON["KC_UI"] && $1 !~ ENVIRON["KC_TEST"] && tolower($1) !~ ENVIRON["KC_THEME"]' |
  KC_INCLUDE="$hex_colour|$function_colour|$font_size" KC_EXCLUDE=$comment_line awk -F '\t' '
    {
      text = $0
      sub(/^[^\t]*\t[^\t]*\t/, "", text)
      if (text !~ ENVIRON["KC_INCLUDE"]) next
      if (text ~ ENVIRON["KC_EXCLUDE"]) next
      printf "%s:%s: %s\n", $1, $2, text
    }
  '

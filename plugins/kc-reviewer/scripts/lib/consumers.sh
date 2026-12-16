#!/usr/bin/env bash
# Sourced by check-walk-receipt.sh and list-screens.sh, after lib/risk-paths.sh: which files use what a changed file
# changes, read from trace-uses.sh's output.

# get_consumers <item> <uses.txt>: prints the files, other than tests and the item itself, that use a name the item changes, one per
# line. Every code use counts, with no cap. Prose and config files, comments, quoted words, plain
# `$name` and `${name}` reads and `name=` assignments, and an enclosing name that is never called do not.
get_consumers() {
  KC_TEST_PATHS=$KC_RISK_TEST_PATHS KC_SOURCE_PATHS=$KC_RISK_SOURCE_PATHS awk -v item="$1" '
    /^name / {
      in_item = (index($0, ", " item "): ") > 0)
      name_text = $2; gsub(/[?!]/, "", name_text)
      name_pattern = ""
      for (position = 1; position <= length(name_text); position++) {
        character = substr(name_text, position, 1)
        name_pattern = name_pattern (index("\\^$.[]|()*+?{}", character) ? "\\" : "") character
      }
      is_enclosing_name = ($3 == "(enclosing,")
      next
    }
    in_item && /^  [^ ]/ {
      consumer = $1; sub(/:[0-9]+:.*$/, "", consumer)
      use_text = $0; sub(/^  [^ ]*:[0-9]+: /, "", use_text)
      is_comment = (use_text ~ /^[ \t]*(#|\/\/|\*|\/\*)/)
      gsub(/"[^"$#]*"/, "", use_text); gsub(/\x27[^\x27]*\x27/, "", use_text); sub(/[ \t]+(#|\/\/).*$/, "", use_text)
      is_item_itself = (consumer == item)
      is_test_file = (consumer ~ ENVIRON["KC_TEST_PATHS"])
      is_code_file = (consumer ~ ENVIRON["KC_SOURCE_PATHS"])
      # A shell ${name} is a plain read; {name(...)} and {name.part} in a page or a template string are uses.
      is_braced_use = (use_text ~ ("[{]" name_pattern "[(.]"))
      is_named = (is_braced_use || use_text ~ ("(^|[^A-Za-z0-9_$\\{])" name_pattern "([^A-Za-z0-9_=]|=[=~]|$)"))
      is_assignment = (use_text ~ ("^[ \t]*((local|const|let|var|export) +)?" name_pattern "[ \t]*=([^=~]|$)"))
      is_command_position_call = (use_text ~ ("(^[ \t]*|[$][(]|[|&;(][ \t]*|then |do )" name_pattern "([( \t.]|$)"))
      is_member_or_argument_call = (use_text ~ ("[^A-Za-z0-9_$.{]" name_pattern "[(.]"))
      is_call = (is_braced_use || is_command_position_call || is_member_or_argument_call)
      is_uncalled_enclosing_name = (is_enclosing_name && !is_call)
      if (is_item_itself || is_test_file || !is_code_file || is_comment || !is_named || is_assignment || is_uncalled_enclosing_name) next
      if (!(consumer in seen)) { seen[consumer] = 1; print consumer }
    }
    /^tests:/ { in_item = 0 }
  ' "$2"
}

# shellcheck shell=bash
# The files a REPL script (JavaScript) may write, read best effort from its text, for the guards that hold file writes.
# In a script that writes, every string that reads as a file counts, as a write may be given it directly, in a loop or
# through a helper. Out of scope: text quoted inside a longer string, which is that string's content (a second script
# in a string, node -e "...", included), and a path with a space in it or no extension. Sourced by
# shell-write-targets.sh, never executed.

# awk that reads the script as code, so that a quote inside a string, a template, a comment or a regular expression
# opens no string of its own, and prints each string that reads as a file. What comes before a path (D + "/a.ts") or
# fills a template is not worked out: it stays as ${...}, which a guard holds. What is added after a path is not seen.
# A script it cannot be sure of has every quoted text in it listed instead: a guard may hold too much, never too little.
# shellcheck disable=SC2016 # awk, not shell
readonly REPL_FILE_STRINGS_AWK='
  # Notes the last token read. Its role says what a / after it does: it divides a "value", starts a regular expression
  # after an "operator", and may do either when "unsure".
  function note_token(role, text) { last_role = role; last_text = text }
  function note_word(word) {
    # After a dot it is a property, whatever its name.
    if (last_text != "." && word ~ /^(return|typeof|case|in|of|do|else|void|delete|await|yield)$/) note_token("operator", word)
    else note_token("value", word)
  }
  function note_mark(character) {
    if (character == "]") note_token("value", character)
    else if (character ~ /[)}]/) note_token("unsure", character)
    else if (character ~ /[+-]/ && character == last_text) note_token("unsure", character character)
    # The = of += keeps the +: what follows is joined to something too.
    else if (character != "=" || last_text != "+") note_token("operator", character)
  }
  # The end of the regular expression that starts at <position>, or 0 when its line ends first.
  function get_regex_end(position,   is_in_class) {
    for (position++; position <= code_length && characters[position] != "\n"; position++) {
      if (characters[position] == "\\") position++
      else if (characters[position] == "[") is_in_class = 1
      else if (characters[position] == "]") is_in_class = 0
      else if (characters[position] == "/" && !is_in_class) return position
    }
    return 0
  }
  # Reads the / at <position>, a division or a whole regular expression; returns where it ends.
  function read_slash(position,   regex_end, at) {
    regex_end = last_role == "value" ? 0 : get_regex_end(position)
    if (regex_end && last_role == "unsure") {
      # The two readings differ only over a quote or a / between the slashes, or a comment that starts at the second.
      for (at = position + 1; at < regex_end; at++) if (characters[at] ~ /["\047`\/]/) return stop_reading()
      if (characters[regex_end + 1] ~ /[\/*]/) regex_end = 0
    }
    if (!regex_end) { note_mark("/"); return position }
    note_token("value", "")
    return regex_end
  }
  function stop_reading() { is_script_unreadable = 1; return code_length }
  # Lists <text> when it reads as a file. A joined path that starts with / may be whole: the text before it can be empty.
  function note_string(text, is_string_joined) {
    if (text !~ /^[^ \t\r\n]+\.[A-Za-z][A-Za-z0-9]*$/) return
    if (is_string_joined) files[++file_count] = "${...}" text
    if (!is_string_joined || text ~ /^\//) files[++file_count] = text
  }
  # Reads the string or template that opens at <position>, the code in its ${ } too; returns where it closes.
  function read_string(position,   quote, text, text_length, is_template, is_string_joined, is_content) {
    quote = characters[position]
    is_template = quote == "`"
    is_string_joined = last_text == "+"
    for (position++; position <= code_length; position++) {
      if (characters[position] == quote) {
        if (!is_content) note_string(text, is_string_joined)
        note_token("value", "")
        return position
      }
      if (!is_template && characters[position] == "\n") break
      if (is_template && characters[position] characters[position + 1] == "${") {
        note_token("operator", "")
        position = read_code(position + 2, 1)
        text = text "${...}"
        continue
      }
      if (characters[position] == "\\") position++
      # A text with a space, or longer than any path, is content: collecting it would only cost time.
      if (characters[position] ~ /[ \t\r\n]/ || ++text_length > MAX_PATH_LENGTH) is_content = 1
      if (!is_content) text = text characters[position]
    }
    return stop_reading()
  }
  # Reads code from <position> to the end, or in a template to the } that closes its ${; returns where it stopped.
  function read_code(position, is_in_template,   character, character_pair, open_braces, word) {
    for (; position <= code_length; position++) {
      character = characters[position]
      character_pair = character characters[position + 1]
      if (character ~ /[ \t\r\n]/) continue
      if (character_pair == "//") {
        while (characters[position + 1] != "\n") position++
      } else if (character_pair == "/*") {
        # Its closing / is the fourth character at the earliest (/**/): /*/ does not close itself.
        position += 3
        while (position <= code_length && characters[position - 1] characters[position] != "*/") position++
        if (position > code_length) return stop_reading()
      } else if (character == "/") {
        position = read_slash(position)
      } else if (character ~ /["\047`]/) {
        position = read_string(position)
      } else if (character ~ WORD_CHARACTER) {
        word = character
        while (characters[position + 1] ~ WORD_CHARACTER) word = word characters[++position]
        note_word(word)
      } else if (character == "}" && is_in_template && !open_braces) {
        return position
      } else {
        if (character == "{") open_braces++
        if (character == "}") open_braces--
        note_mark(character)
      }
    }
    return code_length
  }
  BEGIN {
    MAX_PATH_LENGTH = 4096
    # A letter outside ASCII is part of a name too.
    WORD_CHARACTER = "[A-Za-z0-9_$]|[^ -~\t\r\n]"
    note_token("operator", "")
  }
  { code = code $0 "\n" }
  END {
    code_length = split(code, characters, "")
    read_code(1, 0)
    if (is_script_unreadable) {
      text_count = split(code, texts, /["\047`]/)
      for (at = 1; at <= text_count; at++) note_string(texts[at], 0)
    }
    for (at = 1; at <= file_count; at++) if (!is_printed[files[at]]++) print files[at]
  }'

# get_repl_write_targets <code>: prints the files a REPL script may write, each once, and nothing for a script with no
# write( or edit( and no fs write.
get_repl_write_targets() {
  printf '%s' "$1" | grep -Eq '(^|[^A-Za-z0-9_.])(write|edit) *\(|Bun\.write|writeFile|appendFile' || return 0
  printf '%s\n' "$1" | awk "$REPL_FILE_STRINGS_AWK"
}

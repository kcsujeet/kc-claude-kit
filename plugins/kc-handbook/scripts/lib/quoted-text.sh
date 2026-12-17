# shellcheck shell=bash
# Marks the parts of a shell command that are text, not code, for guards that read a command's words.
# Sourced, never executed.

# awk functions that read shell text a line at a time, the quotes carried from one line to the next.
# get_unquoted_line(line): the line as code: a comment is dropped, and so is quoted text, down to "" when it holds a
# space or an operator. A command substitution inside double quotes is code, and is kept. After the last line
# is_unfinished() is true when a quote or a substitution never closed, so nothing read from the text can be relied on.
# shellcheck disable=SC2016 # awk, not shell
readonly UNQUOTE_AWK='
  function get_unquoted_line(line,   code, position, character, pair, line_length) {
    line_length = length(line)
    for (position = 1; position <= line_length; position++) {
      character = substr(line, position, 1); pair = substr(line, position, 2)
      if (arithmetic_depth > 0) {
        if (character == "(") arithmetic_depth++
        if (character == ")") arithmetic_depth--
        code = code (character == "<" ? " " : character)
      } else if (quote == "") {
        if (character == "\\") { code = code pair; position++ }
        else if (pair == "((" || substr(line, position, 3) == "$((") { arithmetic_depth = 2; position += (pair == "((" ? 1 : 2); code = code "((" }
        else if (pair == "$(") { open_substitution(); code = code pair; position++ }
        else if (character == "(") { open_parens++; code = code character }
        else if (character == ")") { code = code character; if (open_parens > 0) open_parens--; else if (level > 0) close_substitution() }
        else if (character == "\"" || character == "\047") { quote = character; quoted_text = ""; has_escapes = (character == "\"" || substr(line, position - 1, 1) == "$") }
        else if (character == "#" && (position == 1 || substr(line, position - 1, 1) ~ /[ \t;&|(]/)) break
        else code = code character
      } else if (character == "\\" && has_escapes) { quoted_text = quoted_text pair; position++ }
      else if (quote == "\"" && pair == "$(" && substr(line, position, 3) != "$((") { open_substitution(); code = code pair; position++ }
      else if (character == quote) { code = code get_quoted_code(); quote = "" }
      else quoted_text = quoted_text character
    }
    if (quote != "") quoted_text = quoted_text "\n"
    return code
  }
  function get_quoted_code() {
    if (quote == "\"" && quoted_text ~ /`/) return quoted_text
    return (quoted_text ~ /[ \t\n;&|<>()]/) ? "\"\"" : quoted_text
  }
  function open_substitution() { level++; outer_quote[level] = quote; outer_parens[level] = open_parens; quote = ""; open_parens = 0 }
  function close_substitution() { quote = outer_quote[level]; open_parens = outer_parens[level]; quoted_text = ""; has_escapes = 1; level-- }
  function is_unfinished() { return quote != "" || level > 0 || arithmetic_depth > 0 }'

# Prints <command> without its heredoc bodies; the line that opens each heredoc stays. A body goes only once its
# terminator line has come, and a "<<" that opens nothing (inside quotes, after "#", in arithmetic) is not read as one
# (get_unquoted_line). A body goes only when it is text: the heredoc's own command is a text writer or reader (cat,
# tee, grep, wc, sort, head, tail, jq) and every command it is piped to is one too. Any other body stays, since it may
# run (bash <<EOF, . /dev/stdin <<EOF, cat <<EOF | sudo bash, a body given to git). So does a body holding a command
# substitution under an unquoted delimiter. A here-string (<<<) is not a heredoc. Of two heredocs opened on one line
# only the first body goes, so a reader can see the second body's text as commands (a reminder or a denial too many).
# As bash(1), "Here Documents", has it: the delimiter is the word after quote removal, the body ends at a line holding
# only it, and "<<-" strips leading tabs from the body and from that line.
drop_heredoc_bodies() {
  printf '%s\n' "$1" | awk "$UNQUOTE_AWK"'
    function print_held(   i) { for (i = 1; i <= held_count; i++) print held[i]; held_count = 0 }
    # The delimiter of a heredoc whose delimiter is quoted, read from the raw line.
    function get_quoted_delimiter(line,   delimiter) {
      if (!match(line, /<<-?[ \t]*("[^"]*"|\047[^\047]*\047)/)) return ""
      delimiter = substr(line, RSTART, RLENGTH)
      sub(/^<<-?[ \t]*/, "", delimiter)
      return substr(delimiter, 2, length(delimiter) - 2)
    }
    function is_text_command(word) {
      sub(/^.*\//, "", word)
      return word ~ /^(cat|tee|grep|wc|sort|head|tail|jq)$/
    }
    # The first word of a command, past any NAME=value words.
    function get_command_word(command,   words, count, k) {
      count = split(command, words, /[ \t]+/)
      for (k = 1; k <= count; k++) if (words[k] != "" && words[k] !~ /^[A-Za-z_][A-Za-z0-9_]*=/) return words[k]
      return ""
    }
    # Succeeds when the heredoc is given to a text command, and everything it is piped to is one too (a pipe that
    # leads to a command list, a substitution or nothing is not).
    function is_text_heredoc(before, after,   segments, count, k) {
      while (sub(/\$\([^()]*\)/, "", before)) continue
      sub(/^.*(\$\(|;|&&|\|\||\||`)[ \t]*/, "", before)
      if (!is_text_command(get_command_word(before))) return 0
      gsub(/[0-9]*>&[0-9-]*/, " ", after)
      gsub(/\|\|/, ";", after)
      gsub(/\|&/, "|", after)
      count = split(after, segments, /\|/)
      for (k = 2; k <= count; k++) {
        if (segments[k] ~ /[;&(`]/ || !is_text_command(get_command_word(segments[k]))) return 0
      }
      return 1
    }
    terminator != "" {
      line = $0
      # Without jq the tabs in the payload arrive still escaped, as a backslash and a t.
      if (strips_tabs) sub(/^(\t|\\t)+/, "", line)
      if (line == terminator) {
        if (!is_delimiter_quoted && has_substitution) print_held()
        held_count = 0; terminator = ""
      } else {
        held[++held_count] = $0
        if ($0 ~ /\$\(|`/) has_substitution = 1
      }
      next
    }
    {
      print
      code = get_unquoted_line($0)
      if (!match(code, /(^|[^<])<<-?[ \t]*(\\*[^ \t;&|<>()"\047\\]+|"")/)) next
      opener = substr(code, RSTART, RLENGTH)
      if (!is_text_heredoc(substr(code, 1, RSTART + index(opener, "<<") - 2), substr(code, RSTART + RLENGTH))) next
      strips_tabs = (opener ~ /<<-/)
      delimiter = opener
      sub(/^.*<<-?[ \t]*/, "", delimiter)
      is_delimiter_quoted = ($0 ~ /<<-?[ \t]*[^ \t;&|<>()]*["\047\\]/)
      if (delimiter == "\"\"") delimiter = get_quoted_delimiter($0)
      gsub(/\\/, "", delimiter)
      terminator = delimiter
      has_substitution = 0
    }
    END { print_held() }'
}

# mark_quoted_text <command>: prints the command without its heredoc bodies (drop_heredoc_bodies), with each quoted
# span that holds whitespace or ; | & < > replaced by __quoted__ (so text that only mentions a command or a redirect
# is not read as one), and each empty quoted word (BSD sed's `-i ''`) by __empty__. Quotes pair in order, so the
# text between two quoted words is never taken as quoted; a quote in a comment or after a backslash opens no span.
mark_quoted_text() {
  drop_heredoc_bodies "$1" | awk '
    function is_whole_word(before, after,   starts_word, ends_word) {
      starts_word = (before ~ /(^|[ \t\n])$/)
      ends_word = (after ~ /^[ \t\n;]?$/)
      return starts_word && ends_word
    }
    { text = (NR == 1 ? "" : text "\n") $0 }
    END {
      sq = "\047"
      out = ""
      len = length(text)
      i = 1
      while (i <= len) {
        c = substr(text, i, 1)
        if (c == "\\") { out = out substr(text, i, 2); i += 2; continue }
        is_word_start = (i == 1 || substr(text, i - 1, 1) ~ /[ \t\n;&|(]/)
        if (c == "#" && is_word_start) {
          while (i <= len && substr(text, i, 1) != "\n") { out = out substr(text, i, 1); i++ }
          continue
        }
        if (c != "\"" && c != sq) { out = out c; i++; continue }
        j = i + 1
        closed = 0
        while (j <= len) {
          d = substr(text, j, 1)
          if (c == "\"" && d == "\\") { j += 2; continue }
          if (d == c) { closed = 1; break }
          j++
        }
        if (!closed) { out = out substr(text, i); break }
        span = substr(text, i + 1, j - i - 1)
        if (span ~ /[ \t\n;|&<>]/) out = out "__quoted__"
        else if (span == "" && is_whole_word(out, substr(text, j + 1, 1))) out = out "__empty__"
        else out = out substr(text, i, j - i + 1)
        i = j + 1
      }
      print out
    }'
}

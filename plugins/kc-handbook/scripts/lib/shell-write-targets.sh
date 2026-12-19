# shellcheck shell=bash
# The files a shell command writes, and the folder its relative paths start from, read best effort from
# its text, for guards that hold file writes and must not be stepped around through Bash: redirects, tee,
# sed -i / perl -i, and the destination of cp, mv, install and rsync. Out of scope, as their targets are
# not in the command's text or not one path: what a script the command starts writes, patch, git apply
# and other git writes, ed, touch, ln, and commands that set a file's size. Sourced, never executed.

# shellcheck source=quoted-text.sh
. "${BASH_SOURCE[0]%/*}/quoted-text.sh"

# Options of sed and perl that may come before an in-place flag (-i, -pi, -ni).
readonly SHELL_BEFORE_IN_PLACE_FLAG='[nEeprlsaWu0]*'
# A sed or perl option whose value is the script (-e, -ne, -f): the value is the next word, or attached.
readonly SHELL_SCRIPT_FLAG='^-[nEprlsawu0-9]*[ef](.*)$'

# get_known_variable <name> <command>: prints the value the command gives a variable, when its text leaves no doubt: the
# one place the command names it bare is an assignment of plain text, and every statement before it is a plain
# assignment, a `cd` or an `export`, joined by ; && or a line break. Anything else before it (a test, an if, ||, a
# pipe, another command) may skip it, so the variable stays as written; so does any variable when the command runs
# eval, source or `.`, which can set it. HOME, when the command never sets it, is the environment's. Fails for any
# other (a loop variable, a second assignment, a value built by a command).
get_known_variable() {
  local name=$1 shell_command=$2 flat_command rest mention_pattern assignment_pattern mentions=0 value
  local runs_code='(^|[^A-Za-z0-9_.$-])(eval|source)([^A-Za-z0-9_]|$)|(^|[;&|({[:space:]])\.[[:space:]]'
  if [[ "$shell_command" =~ $runs_code ]]; then return 1; fi
  mention_pattern="(^|[^A-Za-z0-9_\$\{-])$name([^A-Za-z0-9_]|\$)"
  rest=$shell_command
  while [ "$mentions" -lt 2 ] && [[ "$rest" =~ $mention_pattern ]]; do
    mentions=$((mentions + 1))
    rest=${rest#*"${BASH_REMATCH[0]}"}
  done
  if [ "$mentions" -eq 0 ] && [ "$name" = HOME ]; then printf '%s\n' "$HOME"; return 0; fi
  [ "$mentions" -eq 1 ] || return 1
  flat_command=${shell_command//$'\n'/;}
  # Groups 1 to 4 are the statements before it, 5 the export, 6 the value.
  assignment_pattern="^[[:space:]]*(((export[[:space:]]+)?[A-Za-z_][A-Za-z0-9_]*=[^[:space:];&|()\`]*|cd[[:space:]]+[^[:space:];&|]+)[[:space:]]*(;|&&)[[:space:]]*)*"
  assignment_pattern+="(export[[:space:]]+)?$name=([^[:space:];&|()\`]*)[[:space:]]*((;|&&).*)?\$"
  [[ "$flat_command" =~ $assignment_pattern ]] || return 1
  value=${BASH_REMATCH[6]//[\'\"]/}
  case "$value" in '' | *__quoted__* | *[\$\`\*\?]*) return 1 ;; esac
  printf '%s\n' "$value"
}

# fill_shell_variables <path> <command>: prints the path with each variable the command's text gives filled in, others
# left as written.
fill_shell_variables() {
  local remaining=$1 shell_command=$2 filled='' reference name replacement
  while [[ "$remaining" =~ ^([^\$]*)(\$([A-Za-z_][A-Za-z0-9_]*)|\$\{([A-Za-z_][A-Za-z0-9_]*)\})(.*)$ ]]; do
    filled+=${BASH_REMATCH[1]}
    remaining=${BASH_REMATCH[5]}
    reference=${BASH_REMATCH[2]}
    name=${BASH_REMATCH[3]}${BASH_REMATCH[4]}
    replacement=$(get_known_variable "$name" "$shell_command") || replacement=$reference
    filled+=$replacement
  done
  printf '%s\n' "$filled$remaining"
}

# is_redirect_operator <token>: succeeds when the token is a redirect that takes its target from the next token.
is_redirect_operator() {
  case $1 in '>' | '>>' | [0-9]'>' | [0-9]'>>' | '&>' | '<>' | [0-9]'<>') ;; *) return 1 ;; esac
}

# is_attached_redirect <token>: succeeds when the token is a redirect with its target glued to it (>out, 2>>log, &>all).
is_attached_redirect() {
  case $1 in '>'* | [0-9]'>'* | '&>'* | '<>'* | [0-9]'<>'*) ;; *) return 1 ;; esac
}

# is_input_redirect <token>: succeeds when the token only reads (<, 0<, <<<, <in.txt, <&3); <> opens for writing.
is_input_redirect() {
  [[ $1 =~ ^[0-9]*\< && ! $1 =~ ^[0-9]*\<\> ]]
}

# is_bare_input_redirect <token>: an input redirect whose file or word is the next token (<, 0<, <<<).
is_bare_input_redirect() {
  [[ $1 =~ ^[0-9]*\<+$ ]]
}

# lift_bracketed_commands <command>: prints the command with each $( ), ( ), <( ), >( ) and backtick pair replaced by
# one word, and the command it held appended after a ';', innermost first. The outer command keeps its name and its
# later words (echo $(date) > out.txt becomes echo $__substitution__ > out.txt ; date). A substitution becomes a word
# holding a $, which callers read as a value the text does not give; a subshell or a process substitution names no
# file. An escaped bracket (sed's \( \)) and a bracket with no partner (a quoted "a)b.md") stay as they are.
# shellcheck disable=SC2016 # the $, brackets and backticks are the characters themselves
lift_bracketed_commands() {
  local text=$1 lifted='' whole word
  local pair_pattern='(^|[^\\])(\$\(|[<>]\(|\()(([^()`]*[^\\()`])?)\)' tick_pattern='`([^`]*)`'
  while true; do
    if [[ $text =~ $pair_pattern ]]; then
      whole=${BASH_REMATCH[0]}
      case ${BASH_REMATCH[2]} in '$(') word='$__substitution__' ;; '(') word=__subshell__ ;; *) word=__process__ ;; esac
      text=${text/"$whole"/"${BASH_REMATCH[1]} $word "}
      lifted+=" ; ${BASH_REMATCH[3]}"
    elif [[ $text =~ $tick_pattern ]]; then
      whole=${BASH_REMATCH[0]}
      text=${text/"$whole"/' $__substitution__ '}
      lifted+=" ; ${BASH_REMATCH[1]}"
    else
      break
    fi
  done
  printf '%s%s' "$text" "$lifted"
}

# get_attached_redirect_target <token>: prints the file glued to a redirect (>out, 2>log, &>all, >&out, and out of >&2>out).
get_attached_redirect_target() {
  local target=${1//[\'\"]/}
  if [[ "$target" =~ ^[0-9]*(\&\>\>?|\>\>?\&?|\<\>)(.*)$ ]]; then target=${BASH_REMATCH[2]}; fi
  if [[ "$target" =~ ^[0-9]+\>+(.+)$ ]]; then target=${BASH_REMATCH[1]}; fi
  printf '%s\n' "$target"
}

# get_copy_destination <argument>...: prints the destination of a cp, mv, install or rsync: the last argument
# that is not a redirect, up to the next ';'.
get_copy_destination() {
  local argument previous_is_redirect=false destination=''
  for argument in "$@"; do
    [ "$argument" = ';' ] && break
    if [ "$previous_is_redirect" = true ]; then previous_is_redirect=false; continue; fi
    if is_redirect_operator "$argument" || is_bare_input_redirect "$argument"; then previous_is_redirect=true; continue; fi
    if is_attached_redirect "$argument" || is_input_redirect "$argument"; then continue; fi
    destination=$argument
  done
  printf '%s\n' "${destination//[\'\"]/}"
}

# get_in_place_files <argument>...: prints the files a sed or perl edits in place, up to the next ';': nothing without
# an in-place flag, else every word that is not an option, a backup suffix, a redirect or the script.
get_in_place_files() {
  local raw_argument argument files='' in_place=false has_script=false skips_next=false suffix_may_follow=false
  for raw_argument in "$@"; do
    argument=${raw_argument//[\'\"]/}
    [ "$argument" = ';' ] && break
    if [[ "$argument" =~ ^-${SHELL_BEFORE_IN_PLACE_FLAG}i ]] || [[ "$argument" == --in-place* ]]; then in_place=true; fi
    if [ "$skips_next" = true ]; then skips_next=false; continue; fi
    if is_redirect_operator "$raw_argument" || is_bare_input_redirect "$raw_argument"; then skips_next=true; continue; fi
    if is_attached_redirect "$raw_argument" || is_input_redirect "$raw_argument" || [ "$raw_argument" = __empty__ ]; then continue; fi
    # BSD sed takes the backup suffix as the word after a bare -i (`-i .bak`).
    if [ "$suffix_may_follow" = true ]; then
      suffix_may_follow=false
      if [[ "$argument" =~ ^\.[^/]*$ ]]; then continue; fi
    fi
    case "$argument" in
      --expression | --file) has_script=true; skips_next=true ;;
      --expression=* | --file=*) has_script=true ;;
      -*)
        if [[ "$argument" =~ ^-${SHELL_BEFORE_IN_PLACE_FLAG}i$ ]]; then suffix_may_follow=true; fi
        if [[ "$argument" =~ $SHELL_SCRIPT_FLAG ]]; then
          has_script=true
          [ -n "${BASH_REMATCH[1]}" ] || skips_next=true
        fi ;;
      *) if [ "$has_script" = true ]; then files+=$argument$'\n'; else has_script=true; fi ;;
    esac
  done
  [ "$in_place" = false ] || printf '%s' "$files"
}

# get_shell_write_targets <command>: prints the paths the command writes, one per line and each once, with the variables
# its text gives filled in; a path still holding a `$` is one the text does not give.
get_shell_write_targets() {
  local path shell_command seen_paths=$'\n'
  shell_command=$(mark_quoted_text "$1")
  while IFS= read -r path; do
    [ -n "$path" ] || continue
    case "$seen_paths" in *$'\n'"$path"$'\n'*) continue ;; esac
    seen_paths+=$path$'\n'
    fill_shell_variables "$path" "$shell_command"
  done < <(list_shell_write_words "$shell_command")
}

# list_shell_write_words <command>: the same paths, as written in the command (quoted-text.sh has marked its text).
list_shell_write_words() {
  local shell_command=$1 raw_token token pending_write_target=false pending_input_file=false command_name='' index
  local command_tokens=()
  shell_command=$(lift_bracketed_commands "$shell_command")
  shell_command=${shell_command//$'\n'/ ; }
  shell_command=${shell_command//&&/ ; }
  shell_command=${shell_command//|/ ; }
  shell_command=${shell_command//;/ ; }
  read -ra command_tokens <<< "$shell_command"
  for ((index = 0; index < ${#command_tokens[@]}; index++)); do
    raw_token=${command_tokens[$index]}
    token=${raw_token//[\'\"]/}
    if [ "$token" = ';' ]; then command_name=''; pending_write_target=false; pending_input_file=false; continue; fi
    if [ "$pending_write_target" = true ]; then printf '%s\n' "$token"; pending_write_target=false; continue; fi
    if [ "$pending_input_file" = true ]; then pending_input_file=false; continue; fi
    if is_redirect_operator "$raw_token"; then pending_write_target=true; continue; fi
    # Copies or closes a stream (>&2, 2>&1, >&10, >&-, >&2-): names no file.
    if [[ "$raw_token" =~ ^[0-9]*\>\&[0-9]*-?$ ]]; then continue; fi
    if is_attached_redirect "$raw_token"; then get_attached_redirect_target "$raw_token"; continue; fi
    # An input redirect reads: neither it nor its file is written.
    if is_bare_input_redirect "$raw_token"; then pending_input_file=true; continue; fi
    if is_input_redirect "$raw_token"; then continue; fi
    # A redirect is read before the command name, so one that comes first (exec 3> log, > out.txt cmd) is still read.
    if [ -z "$command_name" ]; then
      case "$token" in
        [A-Za-z_]*=* | sudo | env | time | command | exec | nohup | do | then | else | '{') continue ;;
      esac
      command_name=${token##*/}
      continue
    fi
    case "$command_name" in
      # A process substitution tee feeds (tee >(gzip > x.gz)) is a command, lifted out, not a file.
      tee) case "$token" in -* | __process__) ;; *) printf '%s\n' "$token" ;; esac ;;
      sed | perl)
        get_in_place_files "${command_tokens[@]:$index}" ;;
      cp | mv | install | rsync)
        get_copy_destination "${command_tokens[@]:$index}" ;;
    esac
  done
}

# get_shell_command_dir <command> <cwd>: prints the folder the command's paths are relative to: the
# target of a leading `cd <dir> &&`, else <cwd>.
get_shell_command_dir() {
  local shell_command=$1 dir=$2
  if [[ "$shell_command" =~ ^[[:space:]]*cd[[:space:]]+([^[:space:]\;\&]+)[[:space:]]*\&\& ]]; then
    dir=${BASH_REMATCH[1]}
    dir=${dir//[\'\"]/}
    case "$dir" in
      '~' | "\$HOME" | "\${HOME}") dir=$HOME ;;
      \~/* | \$HOME/* | \$\{HOME\}/*) dir=$HOME/${dir#*/} ;;
    esac
  fi
  printf '%s\n' "$dir"
}

# resolve_shell_path <path> <dir>: prints <path> as an absolute path: ~/ from the home folder, a
# relative path from <dir> (get_shell_command_dir's folder).
resolve_shell_path() {
  case "$1" in
    /*) printf '%s\n' "$1" ;;
    \~/*) printf '%s\n' "$HOME/${1#\~/}" ;;
    *) printf '%s\n' "$2/$1" ;;
  esac
}

# get_repl_write_targets <code>: prints the quoted paths a REPL script names when it writes with write(, edit( or a
# fs write, best effort (a path built at run time is not in the text).
get_repl_write_targets() {
  local code=$1 quote_chars backtick
  backtick=$(printf '\140') # a literal backtick would end this file's own quoting
  quote_chars="\"'$backtick"
  printf '%s' "$code" | grep -Eq '(^|[^A-Za-z0-9_.])(write|edit)\(|writeFile|appendFile' || return 0
  printf '%s' "$code" | grep -oE "[${quote_chars}][^${quote_chars}[:space:]]+\.[A-Za-z][A-Za-z0-9]*[${quote_chars}]" | tr -d "${quote_chars}"
}

# shellcheck shell=bash
# The files a shell command writes, and the folder its relative paths start from, read best effort from
# its text, for guards that hold file writes and must not be stepped around through Bash: redirects, tee,
# sed -i / perl -i, and the destination of cp, mv, install and rsync. Out of scope, as their targets are
# not in the command's text or not one path: what a script the command starts writes, patch, git apply
# and other git writes, ed, touch, ln, and commands that set a file's size. Sourced, never executed.

# Options of sed and perl that may come before an in-place flag (-i, -pi, -ni).
readonly SHELL_BEFORE_IN_PLACE_FLAG='[nEeprlsaWu0]*'
# A quoted span holding a space, redirect, separator or pipe: text, not a path.
readonly SHELL_QUOTED_TEXT_PATTERN='s/"[^"]*[[:space:]<>;|&][^"]*"/__quoted__/g; s/'"'"'[^'"'"']*[[:space:]<>;|&][^'"'"']*'"'"'/__quoted__/g'

# is_redirect_operator <token>: succeeds when the token is a redirect that takes its target from the next token.
is_redirect_operator() {
  case $1 in '>' | '>>' | [0-9]'>' | [0-9]'>>' | '&>') ;; *) return 1 ;; esac
}

# get_copy_destination <argument>...: prints the destination of a cp, mv, install or rsync: the last argument
# that is not a redirect, up to the next ';'.
get_copy_destination() {
  local argument previous_is_redirect=false destination=''
  for argument in "$@"; do
    [ "$argument" = ';' ] && break
    if [ "$previous_is_redirect" = true ]; then previous_is_redirect=false; continue; fi
    if is_redirect_operator "$argument"; then previous_is_redirect=true; continue; fi
    case "$argument" in
      '>'* | [0-9]'>'* | '&>'*) ;;
      *) destination=$argument ;;
    esac
  done
  printf '%s\n' "${destination//[\'\"]/}"
}

# get_shell_write_targets <command>: prints the paths the command writes, one per line, as written in it.
get_shell_write_targets() {
  local shell_command=$1 raw_token token redirect_target pending_redirect=false command_name='' in_place=false index
  local command_tokens=()
  shell_command=$(printf '%s' "$shell_command" | sed -E "$SHELL_QUOTED_TEXT_PATTERN")
  shell_command=${shell_command//$'\n'/ ; }
  shell_command=${shell_command//&&/ ; }
  shell_command=${shell_command//|/ ; }
  shell_command=${shell_command//;/ ; }
  read -ra command_tokens <<< "$shell_command"
  for ((index = 0; index < ${#command_tokens[@]}; index++)); do
    raw_token=${command_tokens[$index]}
    token=${raw_token//[\'\"]/}
    if [ "$token" = ';' ]; then command_name=''; in_place=false; pending_redirect=false; continue; fi
    if [ -z "$command_name" ]; then
      case "$token" in
        [A-Za-z_]*=* | sudo | env | time | command | exec | nohup | do | then | else | '{' | '(') continue ;;
      esac
      command_name=${token##*/}
      continue
    fi
    if [ "$pending_redirect" = true ]; then printf '%s\n' "$token"; pending_redirect=false; continue; fi
    if is_redirect_operator "$raw_token"; then pending_redirect=true; continue; fi
    case "$raw_token" in
      '>'?*) redirect_target=${token#>}; printf '%s\n' "${redirect_target#>}"; continue ;;
    esac
    case "$command_name" in
      tee) case "$token" in -*) ;; *) printf '%s\n' "$token" ;; esac ;;
      sed | perl)
        if [[ "$token" =~ ^-${SHELL_BEFORE_IN_PLACE_FLAG}i ]] || [[ "$token" == --in-place* ]]; then in_place=true; fi
        if [ "$in_place" = true ]; then printf '%s\n' "$token"; fi ;;
      cp | mv | install | rsync)
        # Later arguments of this command must not match again: the destination is the last one.
        get_copy_destination "${command_tokens[@]:$index}"
        command_name=handled ;;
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

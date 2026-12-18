#!/usr/bin/env bash
# PreToolUse hook on the browser tools (the in-app browser, Playwright, Chrome: every MCP tool whose name says
# browser, playwright or chrome): while the QA flag is off, a call that opens a listed host, or acts on
# the page a listed host last opened, is denied. A QA pass runs only inside a code review, after the review is
# settled, or when the person allows it (kc-reviewer's qa-flag.sh moves the flag; this hook only reads it).
#
# Listed hosts: ${KC_QA_HOSTS_FILE:-~/.claude/kc-qa-hosts.txt}, one per line (an exact host, or *.suffix for its
# subdomains; blank lines and # comments ignored), plus localhost, 127.0.0.1, [::1] and *.localhost, always. Any other host
# (docs, pull requests, tickets) passes.
#
# Reproducing is not held: an app on a local port (localhost, 127.0.0.1, [::1], *.localhost) passes when the folder
# serving that port is in a git checkout with no change against its merge base with the default branch (origin/HEAD,
# else origin/main, origin/master, main, master): nothing committed, nothing uncommitted, no untracked file (ignored
# files do not count). Every listener on the port is judged (lsof), by its own folder, never the session's, and so is
# its command line: a server told to serve a path outside its checkout (absolute, relative or --option=path), or run
# from or serving an ignored folder (built output), is held; a script it runs from node_modules is not. Held as below: no listener, no checkout, any change, no
# port, a listed host that is not local.
# Not caught: a clean front end that talks to a changed local back end on another port. Only the app opened is judged.
#
# Every call that carries a URL (anywhere in its input, including inside a script's text) records its host as
# the session's last opened host and port (${KC_QA_STATE_DIR:-~/.claude/kc-qa-state}/<session>.authority). A call with no URL
# (a click, typing, a screenshot) is judged by that host: refused when it is listed and the flag is off, passed
# when it is unlisted or no host was opened yet. A refused navigation still records its host, so the click that
# follows it is refused too.
#
# The flag is on when ${KC_QA_DIR:-~/.claude/kc-qa}/allowed-<key>.flag exists, <key> naming the session's checkout
# (its top folder, resolved) as qa-flag.sh does. Without jq the hook allows. Prints the deny JSON or nothing.
# Always exits 0. Hook schema: https://code.claude.com/docs/en/hooks
set -u

# shellcheck source=../scripts/lib/kit-path.sh
. "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib/kit-path.sh"
# shellcheck source=/dev/null
. "$(kit_plugin_root kc-handbook)/scripts/lib/default-branch.sh"

readonly BROWSER_TOOL='^mcp__.*([Bb]rowser|[Pp]laywright|[Cc]hrome).*'
readonly URL_PATTERN='[A-Za-z][A-Za-z0-9+.-]*://[^/?#[:space:]"'"'"'\`)<>]+'

command -v jq >/dev/null 2>&1 || exit 0
payload=$(cat)
[ "$(printf '%s' "$payload" | jq -r '.hook_event_name // empty' 2>/dev/null)" = PreToolUse ] || exit 0
tool_name=$(printf '%s' "$payload" | jq -r '.tool_name // empty' 2>/dev/null)
printf '%s' "$tool_name" | grep -Eq "$BROWSER_TOOL" || exit 0
session_id=$(printf '%s' "$payload" | jq -r '.session_id // empty' 2>/dev/null)
session_cwd=$(printf '%s' "$payload" | jq -r '.cwd // empty' 2>/dev/null)
[ -n "$session_cwd" ] || session_cwd=$PWD

hosts_file=${KC_QA_HOSTS_FILE:-$HOME/.claude/kc-qa-hosts.txt}
state_dir=${KC_QA_STATE_DIR:-$HOME/.claude/kc-qa-state}
qa_dir=${KC_QA_DIR:-$HOME/.claude/kc-qa}

# is_local <host>: succeeds for localhost, 127.0.0.1, [::1] and *.localhost, the hosts a checkout on this machine serves.
is_local() {
  case "$1" in localhost | 127.0.0.1 | '[::1]' | *.localhost) return 0 ;; esac
  return 1
}

# is_listed <host>: succeeds for a local host and any line of the hosts file that names the host.
is_listed() {
  local host=$1 entry
  ! is_local "$host" || return 0
  [ -r "$hosts_file" ] || return 1
  while IFS= read -r entry || [ -n "$entry" ]; do
    entry=$(printf '%s' "${entry%%#*}" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
    [ -n "$entry" ] || continue
    # shellcheck disable=SC2254 # the entry is a pattern on purpose: *.suffix
    case "$host" in $entry) return 0 ;; esac
  done < "$hosts_file"
  return 1
}

# The host and port (host:port, or host with none) of every URL in the call's input, in order, lower case,
# without user or scheme.
get_authorities() {
  printf '%s' "$payload" | jq -r '[.tool_input | .. | strings] | .[]' 2>/dev/null | grep -oE "$URL_PATTERN" \
    | sed -E 's|^[A-Za-z][A-Za-z0-9+.-]*://||; s|^[^@]*@||' | tr '[:upper:]' '[:lower:]'
}

# get_host <authority>: the host of host:port or host (a bracketed IPv6 host keeps its brackets).
get_host() {
  case "$1" in
    \[*\]*) printf '%s]' "${1%%]*}" ;;
    *) printf '%s' "${1%%:*}" ;;
  esac
}

# get_port <authority>: the port of host:port, nothing when there is none.
get_port() {
  case "$1" in
    \[*\]:[0-9]*) printf '%s' "${1##*]:}" ;;
    \[*) ;;
    *:[0-9]*) printf '%s' "${1##*:}" ;;
  esac
}

# get_listener_pids <port>: every process listening on the port (one per address, 127.0.0.1 and [::1] can differ),
# nothing when none does.
get_listener_pids() {
  command -v lsof >/dev/null 2>&1 || return 0
  lsof -nP -iTCP:"$1" -sTCP:LISTEN -t 2>/dev/null | sort -u
}

# get_served_folder <pid>: the folder the process runs in.
get_served_folder() {
  lsof -a -p "$1" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p' | head -n 1
}

# is_unchanged_checkout <top>: succeeds when the checkout has no change against its merge base with the default branch
# (get_default_branch_ref, so a local commit on main is a change against origin/main): nothing committed since,
# nothing uncommitted, no untracked file even when the repo's status.showUntrackedFiles says no. Ignored files do not
# count.
is_unchanged_checkout() {
  local head base merge_base
  head=$(git -C "$1" rev-parse -q --verify HEAD 2>/dev/null) || return 1
  base=$(get_default_branch_ref "$1")
  [ -n "$base" ] || return 1
  merge_base=$(git -C "$1" merge-base HEAD "$base" 2>/dev/null) || return 1
  [ "$merge_base" = "$head" ] || return 1
  [ -z "$(git -C "$1" status --porcelain --untracked-files=normal 2>/dev/null)" ]
}

# is_unignored_checkout_path <path> <top>: succeeds when the path is the checkout top or inside it and git does not
# ignore it, so what the server reads there is what git compares. An ignored folder (built output such as dist/) is not.
is_unignored_checkout_path() {
  case "$1" in "$2") return 0 ;; "$2"/*) ;; *) return 1 ;; esac
  ! git -C "$2" check-ignore -q -- "$1" 2>/dev/null
}

# is_command_inside <pid> <folder> <top>: succeeds when every path in the process's arguments (the program itself
# aside), absolute or relative to the folder it runs in, and every --option=value path, is in the checkout: a folder
# git does not ignore, or a file (a script the server runs may sit in an ignored dependency folder such as
# node_modules). So a server started here does not serve another folder or an ignored one. An absolute path that does
# not exist is held: the command line is split at spaces, so it may be half of a path with a space in it.
is_command_inside() {
  local folder=$2 top=$3 word path parent
  # shellcheck disable=SC2046 # the command line is split into words on purpose
  set -- $(ps -o command= -p "$1" 2>/dev/null)
  shift 2>/dev/null || return 0
  for word in "$@"; do
    path=${word#*=}
    case "$path" in /*) [ -e "$path" ] || return 1 ;; *) path=$folder/$path ;; esac
    # a relative word that names nothing is an option or a value, not a path; a symlinked path (macOS /var, /tmp)
    # is compared as what it points at
    [ -e "$path" ] || continue
    if [ -d "$path" ]; then
      path=$(cd -P "$path" && pwd -P)
      is_unignored_checkout_path "$path" "$top" || return 1
    else
      parent=$(cd -P "$(dirname "$path")" && pwd -P)
      case "$parent" in "$top" | "$top"/*) ;; *) return 1 ;; esac
    fi
  done
  return 0
}

# is_reproduction <port>: succeeds when every app listening on the port is served from a checkout with no change,
# from folders of that checkout git does not ignore. A hand edit inside an ignored dependency folder the server reads
# (node_modules) stays outside this check.
is_reproduction() {
  local pids pid folder top
  pids=$(get_listener_pids "$1")
  [ -n "$pids" ] || return 1
  for pid in $pids; do
    folder=$(get_served_folder "$pid")
    [ -d "$folder" ] || return 1
    folder=$(cd -P "$folder" && pwd -P)
    # git prints the checkout top as a physical path, like the folder it is asked from
    top=$(git -C "$folder" rev-parse --show-toplevel 2>/dev/null) || return 1
    is_unignored_checkout_path "$folder" "$top" && is_unchanged_checkout "$top" && is_command_inside "$pid" "$folder" "$top" || return 1
  done
}

get_flag_key() {
  local top
  top=$(git -C "$session_cwd" rev-parse --show-toplevel 2>/dev/null) || top=$session_cwd
  top=$(cd -P "$top" 2>/dev/null && pwd -P) || top=$session_cwd
  printf '%s' "$top" | git hash-object --stdin
}

state_file=$state_dir/${session_id:-none}.authority
authorities=$(get_authorities)
if [ -n "$authorities" ]; then
  checked=$authorities
  { mkdir -p "$state_dir" && printf '%s\n' "$(printf '%s\n' "$authorities" | tail -n 1)" > "$state_file"; } 2>/dev/null \
    || echo "guard-qa-hosts: could not remember the authority (host and port) in $state_dir, so a later call with no URL will not be held" >&2
else
  checked=$(cat "$state_file" 2>/dev/null || true)
fi
[ -n "$checked" ] || exit 0

listed_authorities=""
while IFS= read -r authority; do
  [ -n "$authority" ] || continue
  if is_listed "$(get_host "$authority")"; then listed_authorities="$listed_authorities$authority"$'\n'; fi
done <<< "$checked"
[ -n "$listed_authorities" ] || exit 0
[ ! -f "$qa_dir/allowed-$(get_flag_key).flag" ] || exit 0

# A local app is judged by the folder serving its port, never by the session's folder: one served from a checkout
# with no change is being looked at to reproduce a problem, which is not held. Anything else listed is held.
held_host=""
while IFS= read -r authority; do
  [ -n "$authority" ] || continue
  host=$(get_host "$authority")
  port=$(get_port "$authority")
  if is_local "$host" && [ -n "$port" ] && is_reproduction "$port"; then continue; fi
  held_host=$host
  break
done <<< "$listed_authorities"
[ -n "$held_host" ] || exit 0

reason="Blocked by the kc-qa plugin: QA runs only after a settled code review, and the QA switch for this checkout is off. Turn it on with kc-reviewer's qa-flag.sh: on --own after your own change's clean record, or on --report <report> after a teammate's review. It names each finding not yet settled; settle those, and never ask the person to allow QA. This browser call is on $held_host, a host in $hosts_file (localhost always is). Hosts not in that file (docs, pull requests, tickets) are not held, and reproducing a problem on a checkout with no changes is not held (the app on a local port, served from a folder with nothing committed, uncommitted or untracked since the default branch). Don't work around this. Any other route is caught."
jq -n --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
exit 0

#!/usr/bin/env bash
# PreToolUse hook on the browser tools (the in-app browser, Playwright, Chrome: every MCP tool whose name says
# browser, playwright or chrome): while the QA flag is off, a call that opens a listed host, or acts on
# the page a listed host last opened, is denied. A QA pass runs only inside a code review, after the review is
# settled, or when the person allows it (kc-reviewer's qa-flag.sh moves the flag; this hook only reads it).
#
# Listed hosts: ${KC_QA_HOSTS_FILE:-~/.claude/kc-qa-hosts.txt}, one per line (an exact host, or *.suffix for its
# subdomains; blank lines and # comments ignored). Any other host (docs, pull requests, tickets) passes. An app on
# this machine (localhost, *.localhost, 127.0.0.1, [::1]) always passes, so it can be opened while it is built.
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

# is_listed <host>: succeeds for a host a line of the hosts file names, never for an app on this machine.
is_listed() {
  local host=$1 entry
  case "$host" in localhost | 127.0.0.1 | '[::1]' | *.localhost) return 1 ;; esac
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

held_host=""
while IFS= read -r authority; do
  [ -n "$authority" ] || continue
  host=$(get_host "$authority")
  if is_listed "$host"; then held_host=$host; break; fi
done <<< "$checked"
[ -n "$held_host" ] || exit 0
[ ! -f "$qa_dir/allowed-$(get_flag_key).flag" ] || exit 0

reason="Blocked by the kc-qa plugin: QA runs only after a settled code review, and the QA switch for this checkout is off. Turn it on with kc-reviewer's qa-flag.sh: on --own after your own change's clean record, or on --report <report> after a teammate's review. It names each finding not yet settled; settle those, and never ask the person to allow QA. This browser call is on $held_host, a host in $hosts_file. Hosts not in that file (docs, pull requests, tickets) and apps on this machine are not held. Don't work around this. Any other route is caught."
jq -n --arg reason "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $reason}}'
exit 0

#!/usr/bin/env bash
# The QA flag (code-review §G8): the agent's QA runs only while the flag is on. Only this script
# moves it, in order, and checks proof; guard-review-walk.sh refuses a direct write or deletion of its file,
# a QA receipt while it is off, and (kc-qa's guard-qa-hosts.sh) a browser call to a listed host.
#
#   qa-flag.sh on --own [--dir <dir>] [--transcript <file>]
#       Your own change: needs a clean kc-process:self-correct record for the content (self-correct-record.sh).
#   qa-flag.sh on --report <report-file> [--dir <dir>] [--transcript <file>]
#       A teammate's PR: needs the finished review report (check-review-report.sh passes on it).
#       Both are one QA run of the content: refused when the branch's approved plan sets fewer QA runs than this
#       would be on that content (process-plan.sh qa), unless the person typed "approve extra QA".
#   qa-flag.sh on --person --transcript <file> [--dir <dir>]
#       The person's own words: a message that is "allow QA" and nothing else (the older "allow QA walk" holds the same
#       words), once for each time it is used. Skips the plan's count.
#   qa-flag.sh off --done [--dir <dir>]
#       The QA run wrote its receipt (guard-review-walk.sh runs this): the flag goes off and the content's run is counted.
#   qa-flag.sh off --person --transcript <file> [--dir <dir>]
#       The person typed "stop QA" as a whole message (or the older "stop QA walk").
#   qa-flag.sh status [--dir <dir>]
#       Prints "on <by>" and exits 0, or "off" and exits 1.
#
# State is one folder, ${KC_QA_DIR:-$HOME/.claude/kc-qa}: allowed-<key>.flag (the flag), walks-<key>.txt (the content of each
# finished QA run; the name is the older one, kept so a count already written still holds), person-<key>.txt (how many typed "allow QA" were used); <key> names the checkout. A checkout with no
# flag is off. Exit 0 on success, 1 on a refusal (the reason on stdout), 2 on a usage error.
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"

readonly ALLOW_PHRASE='allow QA'
readonly STOP_PHRASE='stop QA'
readonly OLD_ALLOW_PHRASE='allow QA walk'
readonly OLD_STOP_PHRASE='stop QA walk'
qa_dir=${KC_QA_DIR:-$HOME/.claude/kc-qa}

print_usage() {
  echo "usage: $(basename "$0") on (--own | --report <file> | --person) [--dir <dir>] [--transcript <file>] | off (--done | --person) [--dir <dir>] [--transcript <file>] | status [--dir <dir>]" >&2
  exit 2
}

# get_key <dir>: names the checkout <dir> is in (its top folder, resolved), the same way kc-qa's guard-qa-hosts.sh does.
get_key() {
  local top
  top=$(git -C "$1" rev-parse --show-toplevel 2>/dev/null) || top=$1
  top=$(cd -P "$top" 2>/dev/null && pwd -P) || top=$1
  printf '%s' "$top" | git hash-object --stdin
}

refuse() {
  printf '%s\n' "$1"
  exit 1
}

[ "$#" -ge 1 ] || print_usage
action=$1
shift
mode="" report="" dir=. transcript=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --own | --person) mode=${1#--}; shift ;;
    --done) mode="done"; shift ;;
    --report) [ "$#" -ge 2 ] || print_usage; mode=report; report=$2; shift 2 ;;
    --dir) [ "$#" -ge 2 ] || print_usage; dir=$2; shift 2 ;;
    --transcript) [ "$#" -ge 2 ] || print_usage; transcript=$2; shift 2 ;;
    *) print_usage ;;
  esac
done
key=$(get_key "$dir")
flag_file=$qa_dir/allowed-$key.flag
# The run-count file keeps its older name (walks-<key>.txt), like walk-receipt.tsv: an install that wrote it still counts.
runs_file=$qa_dir/walks-$key.txt
person_file=$qa_dir/person-$key.txt

# check_person <phrase>: succeeds when the person typed <phrase> more times than the flag script has used it.
check_person() {
  local phrase=$1 old_phrase=$OLD_STOP_PHRASE new_phrase_count old_phrase_count typed used=0 process_root next_step="QA stays on until it ends (off --done)."
  [ "$phrase" != "$ALLOW_PHRASE" ] || { next_step="Settle the review instead."; old_phrase=$OLD_ALLOW_PHRASE; }
  process_root=$(kit_plugin_root kc-process 2>/dev/null) || refuse "qa-flag: the person's words are read with kc-process, which is not installed"
  # shellcheck source=/dev/null
  . "$process_root/scripts/lib/hook-input.sh"
  type count_whole_typed_messages > /dev/null 2>&1 || refuse "qa-flag: the installed kc-process is too old to read a whole typed message; update it (/reload-plugins) and try again"
  new_phrase_count=$(count_whole_typed_messages "$transcript" "$phrase" "$dir")
  old_phrase_count=$(count_whole_typed_messages "$transcript" "$old_phrase" "$dir")
  typed=$((new_phrase_count + old_phrase_count))
  [ "$phrase" != "$ALLOW_PHRASE" ] || { [ ! -f "$person_file" ] || used=$(cat "$person_file"); }
  [ "${typed:-0}" -gt "$used" ] || refuse "qa-flag: the person has not typed \"$phrase\" as a whole message (typed on this branch, not used already). Those words are theirs to offer: never ask for them. $next_step"
}

get_tree() { (cd "$dir" && bash "$scripts_dir/tree-hash.sh" 2>/dev/null); }

case "$action" in
  on)
    case "$mode" in
      own | report | person) ;;
      *) print_usage ;;
    esac
    tree=$(get_tree) || tree=""
    case "$mode" in
      own)
        process_root=$(kit_plugin_root kc-process 2>/dev/null) || refuse "qa-flag: the self-correct record is read with kc-process, which is not installed"
        record=$(cd "$dir" && bash "$process_root/scripts/self-correct-record.sh" check "$tree" 2>/dev/null) || record=""
        if ! grep -qx 'clean=yes' <<< "$record"; then
          unsettled=$(sed -n 's/^unsettled=/  /p' <<< "$record")
          [ -z "$unsettled" ] || unsettled=$'\n'"Not settled yet:"$'\n'"$unsettled"
          refuse "qa-flag: this content (tree $tree) has no clean kc-process:self-correct record. Finish the review rounds and settle every finding: fix it, drop it with its reason, or move it to a named ticket or pull request; then write the record. Ask the person about a finding that the code, the ticket and the history cannot settle, never to allow QA.$unsettled"
        fi ;;
      report)
        [ -r "$report" ] || refuse "qa-flag: the review report $report cannot be read"
        bash "$scripts_dir/check-review-report.sh" "$report" >/dev/null 2>&1 || refuse "qa-flag: $report is not a finished review report (check-review-report.sh fails on it)" ;;
      person)
        check_person "$ALLOW_PHRASE" ;;
    esac
    if [ "$mode" != person ]; then
      # One QA run per content: the plan's count, from this content's finished runs.
      process_root=$(kit_plugin_root kc-process 2>/dev/null) || process_root=""
      if [ -f "$process_root/scripts/process-plan.sh" ]; then
        done_runs=0
        [ ! -f "$runs_file" ] || done_runs=$(grep -cFx "$tree" "$runs_file" || true)
        # An older kc-process (a separate install) has no `qa` subcommand and exits 2: ask it with `walks`.
        plan_status=0
        probe_errors=$(mktemp)
        bash "$process_root/scripts/process-plan.sh" qa $((done_runs + 1)) --dir "$dir" --transcript "$transcript" 2> "$probe_errors" || plan_status=$?
        [ "$plan_status" -eq 2 ] || cat "$probe_errors" >&2
        rm -f "$probe_errors"
        if [ "$plan_status" -eq 2 ]; then
          plan_status=0
          bash "$process_root/scripts/process-plan.sh" walks $((done_runs + 1)) --dir "$dir" --transcript "$transcript" || plan_status=$?
        fi
        [ "$plan_status" -eq 0 ] || exit 1
      fi
    else
      mkdir -p "$qa_dir"
      used=0
      [ ! -f "$person_file" ] || used=$(cat "$person_file")
      printf '%s\n' $((used + 1)) > "$person_file"
    fi
    mkdir -p "$qa_dir"
    printf 'by=%s\ntree=%s\nstarted=%s\n' "$mode" "$tree" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$flag_file"
    echo "qa-flag: on ($mode)"
    ;;
  off)
    case "$mode" in
      done)
        tree=$(get_tree) || tree=""
        if [ -n "$tree" ]; then mkdir -p "$qa_dir"; printf '%s\n' "$tree" >> "$runs_file"; fi ;;
      person) check_person "$STOP_PHRASE" ;;
      *) print_usage ;;
    esac
    rm -f "$flag_file"
    echo "qa-flag: off"
    ;;
  status)
    if [ -f "$flag_file" ]; then echo "on $(sed -n 's/^by=//p' "$flag_file" | head -n 1)"; else echo off; exit 1; fi
    ;;
  *) print_usage ;;
esac

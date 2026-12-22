#!/usr/bin/env bash
# Saves what each reviewer returned, word for word, so the session never types a report out again.
#
# Usage: save-review-reports.sh <round-dir> <agent id or file>...
#
#   <round-dir>        The review round: a report goes to verdicts/<reviewer>.txt, the skeptic's to skeptic.txt.
#   <agent id or file> A reviewer's id (its transcript is found under ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects), or
#                      a file: that transcript (JSON lines), or plain text holding the report.
#
# Reads the last message of the transcript that holds a report, so a later one replaces the first. Saves nothing from
# a reviewer that returned no report, names it and exits 1, after saving the others. Exits 2 on a usage error.
# Needs jq for a transcript.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -ge 2 ] || { echo "usage: $script_name <round-dir> <agent id or file>..." >&2; exit 2; }
round_dir=$1
shift
[ -d "$round_dir" ] || { echo "$script_name: $round_dir is not a folder" >&2; exit 2; }
mkdir -p "$round_dir/verdicts"
readonly REPORT_START='^REVIEW:'
projects_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects

# Prints the transcript of an agent id, or nothing.
find_transcript() {
  grep -Eqx '[A-Za-z0-9_-]+' <<< "$1" || return 0
  find "$projects_dir" -type f -name "agent-$1.jsonl" 2>/dev/null | head -n 1
}

# Prints the text holding the reports: the last assistant message with one, or the file itself when it is plain text.
read_returned_text() {
  if head -n 1 "$1" | jq -e 'type == "object"' > /dev/null 2>&1; then
    jq -rs --arg start "$REPORT_START" '[.[] | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text | select(split("\n") | any(test($start)))] | last // ""' "$1"
  else
    cat "$1"
  fi
}

has_missing_report=false
for source in "$@"; do
  source_file=$source
  [ -f "$source_file" ] || source_file=$(find_transcript "$source")
  if [ -z "$source_file" ]; then echo "$script_name: no file or agent transcript for $source"; has_missing_report=true; continue; fi
  returned_text=$(read_returned_text "$source_file")
  if ! grep -Eq "$REPORT_START" <<< "$returned_text"; then echo "$script_name: $source returned no REVIEW: report: ask that reviewer for it"; has_missing_report=true; continue; fi
  awk -v round_dir="$round_dir" '
    function flush_report() {
      if (out == "") return
      sub(/\n+$/, "", report)
      print report > out; close(out); print "saved " out
      out = ""
    }
    /^[[:space:]]*```/ { next }
    /^REVIEW:/ {
      flush_report(); name = $2; gsub(/[^A-Za-z0-9_-]/, "", name)
      out = name == "skeptic" ? round_dir "/skeptic.txt" : round_dir "/verdicts/" name ".txt"; report = $0 "\n"; next
    }
    out != "" { report = report $0 "\n" }
    END { flush_report() }' <<< "$returned_text"
done
! $has_missing_report || exit 1

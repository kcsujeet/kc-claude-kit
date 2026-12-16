#!/usr/bin/env bash
# Saves what each reviewer returned, word for word, so the session never types a block out again.
#
# Usage: save-topic-blocks.sh <round-dir> <agent id or file>...
#
#   <round-dir>        The review round: a block goes to verdicts/<topic>.txt, the skeptic's to skeptic.txt.
#   <agent id or file> A reviewer's id (its transcript is found under ${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects), or
#                      a file: that transcript (JSON lines), or plain text holding the block.
#
# Reads the last message of the transcript that holds a block, so a regraded block replaces the first one. Every
# `TOPIC:` block is saved with a `REVIEWER: <id>` line when it has none. Saves nothing from a reviewer that returned
# no block, names it and exits 1, after saving the others. Exits 2 on a usage error. Needs jq for a transcript.
set -euo pipefail

script_name=$(basename "$0")
[ "$#" -ge 2 ] || { echo "usage: $script_name <round-dir> <agent id or file>..." >&2; exit 2; }
round_dir=$1
shift
[ -d "$round_dir" ] || { echo "$script_name: $round_dir is not a folder" >&2; exit 2; }
mkdir -p "$round_dir/verdicts"
readonly BLOCK_START='^(TOPIC|SKEPTIC):'
projects_dir=${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects

# Prints the transcript of an agent id, or nothing.
find_transcript() {
  grep -Eqx '[A-Za-z0-9_-]+' <<< "$1" || return 0
  find "$projects_dir" -type f -name "agent-$1.jsonl" 2>/dev/null | head -n 1
}

# Prints the text holding the blocks: the last assistant message with one, or the file itself when it is plain text.
read_returned_text() {
  if head -n 1 "$1" | jq -e 'type == "object"' > /dev/null 2>&1; then
    jq -rs --arg start "$BLOCK_START" '[.[] | select(.type == "assistant") | .message.content[]? | select(.type == "text") | .text | select(split("\n") | any(test($start)))] | last // ""' "$1"
  else
    cat "$1"
  fi
}

has_missing_block=false
for source in "$@"; do
  source_file=$source
  [ -f "$source_file" ] || source_file=$(find_transcript "$source")
  if [ -z "$source_file" ]; then echo "$script_name: no file or agent transcript for $source"; has_missing_block=true; continue; fi
  reviewer_id=$(basename "$source_file"); reviewer_id=${reviewer_id%.*}; reviewer_id=${reviewer_id#agent-}
  returned_text=$(read_returned_text "$source_file")
  if ! grep -Eq "$BLOCK_START" <<< "$returned_text"; then echo "$script_name: $source returned no TOPIC: or SKEPTIC: block: ask that reviewer for it"; has_missing_block=true; continue; fi
  awk -v round_dir="$round_dir" -v reviewer_id="$reviewer_id" '
    function flush_block() {
      if (out == "") return
      sub(/\n+$/, "", block)
      if (is_topic && !has_reviewer) sub(/\n/, "\nREVIEWER: " reviewer_id "\n", block)
      print block > out; close(out); print "saved " out
      out = ""
    }
    /^[[:space:]]*```/ { next }
    /^TOPIC:/ {
      flush_block(); topic = $2; gsub(/[^A-Za-z0-9_-]/, "", topic)
      out = round_dir "/verdicts/" topic ".txt"; block = $0 "\n"; is_topic = 1; has_reviewer = 0; next
    }
    /^SKEPTIC:/ { flush_block(); out = round_dir "/skeptic.txt"; block = $0 "\n"; is_topic = 0; next }
    out == "" { next }
    /^REVIEWER:/ { has_reviewer = 1 }
    { block = block $0 "\n" }
    END { flush_block() }' <<< "$returned_text"
done
! $has_missing_block || exit 1

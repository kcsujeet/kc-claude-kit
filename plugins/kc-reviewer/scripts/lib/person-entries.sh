# shellcheck shell=bash
# Prints the few transcript entries that can hold the person's words, without reading the whole transcript each
# time. A guard asks for them before every edit, and a long session's transcript passes 90 MB, so a full read made
# each edit wait longer the longer the session ran. Sourced, never executed. Needs jq, as every reader of these does.
#
# print_person_entries <transcript>: prints, as JSON lines in transcript order:
#   - user entries with a text or a text block, or with the answers to a question tool call. Only the fields the
#     readers use are kept (typed-message.jq, feedback-ledger.sh): a tool result keeps its id and loses its content.
#   - assistant entries that call the question tool (AskUserQuestion), as the ids of those calls
#   - messages typed while a turn ran (queued_command attachments)
# It says which entries could matter, never which are the person's: that stays with the readers, so an entry keeps the
# marks they judge by (isMeta, isCompactSummary, isSidechain). A line that is not whole JSON is skipped.
#
# What was found so far is kept in one file per transcript under ${KC_PERSON_ENTRIES_DIR:-<temp dir>/kc-person-entries-<uid>},
# whose first line says how many bytes were read. A transcript only grows, so the next call reads what was added
# after them. When the bytes just before that point changed, or the transcript got shorter, it is read again from the
# start. When any step of that fails (no folder of its own, a full disk), the transcript is read whole and nothing kept.

readonly PERSON_ENTRIES_FORMAT=1
# A transcript that replaced the one read before would need these same bytes at the same point to pass for it.
readonly PERSON_ENTRIES_MARK_BYTES=512
# No hook runs this long: a working folder older than this was left by one that was stopped.
readonly PERSON_ENTRIES_STALE_MINUTES=60
readonly PERSON_ENTRY_LINE='"type" *: *"user"|"AskUserQuestion"|"queued_command"'

# shellcheck disable=SC2016 # jq program text
readonly PERSON_ENTRIES_JQ='
  def get_kept_block: if .type == "text" then { type, text } else { type, tool_use_id } end;
  def get_kept_content: if type == "array" then map(objects | get_kept_block) else . end;
  def has_text: type == "string" or (type == "array" and any(.[]; .type == "text"));
  def get_person_entry:
    if .type == "user" then
      { type, isMeta, isCompactSummary, isSidechain, timestamp, message: { content: (.message.content | get_kept_content) },
        toolUseResult: (.toolUseResult | if type == "object" and .answers != null then { answers } else null end) }
      | select(.toolUseResult != null or (.message.content | has_text))
    elif .type == "assistant" then
      { type, message: { content: [.message.content[]? | objects | select(.type == "tool_use" and .name == "AskUserQuestion") | { type, name, id }] } }
      | select(.message.content | length > 0)
    elif .type == "attachment" and .attachment.type == "queued_command" then
      { type, isSidechain, timestamp, attachment: { type: .attachment.type, commandMode: .attachment.commandMode, prompt: (.attachment.prompt | get_kept_content) } }
    else empty end;
  objects | get_person_entry?'

# select_person_lines <file>: the lines that can hold an entry. No match is no failure, and a byte that is not text (a
# write a crash cut short) hides no line after it (-a).
select_person_lines() { LC_ALL=C grep -aE "$PERSON_ENTRY_LINE" "$1" || [ "$?" -eq 1 ]; }

# find_person_entries <file>: the entries in the transcript lines of the file; fails when the search does. The lines are
# read one by one only when one of them is no whole JSON: jq -R garbles a character that crosses its read buffer.
find_person_entries() (
  set -o pipefail
  if entries=$(select_person_lines "$1" | jq -c "$PERSON_ENTRIES_JQ" 2>/dev/null); then
    [ -z "$entries" ] || printf '%s\n' "$entries"
  else
    select_person_lines "$1" | jq -cR "fromjson? | $PERSON_ENTRIES_JQ"
  fi
)

# get_person_entries_folder: prints the folder the found entries are kept in, made private to this user; fails when
# it cannot be made or belongs to someone else.
get_person_entries_folder() {
  local folder=${KC_PERSON_ENTRIES_DIR:-}
  [ -n "$folder" ] || { folder=${TMPDIR:-/tmp}; folder=${folder%/}/kc-person-entries-$(id -u); }
  (umask 077 && mkdir -p "$folder") 2>/dev/null || return 1
  [ ! -L "$folder" ] || return 1
  [ -O "$folder" ] || return 1
  printf '%s\n' "$folder"
}

# get_transcript_read_mark <transcript> <byte count>: a checksum of the bytes just before that point.
get_transcript_read_mark() {
  local from=$(($2 - PERSON_ENTRIES_MARK_BYTES))
  [ "$2" -gt 0 ] || return 0
  [ "$from" -ge 0 ] || from=0
  tail -c "+$((from + 1))" "$1" | head -c "$(($2 - from))" | cksum | tr -s ' \t' '-'
}

# get_transcript_read_byte_count <found file> <transcript>: how many bytes of the transcript the found file covers; 0
# when it covers none, is of another format, or the transcript is no longer the one it was made from.
get_transcript_read_byte_count() {
  local format byte_count mark
  IFS=$'\t' read -r format byte_count mark < <(head -n 1 "$1" | jq -r 'select(.read_bytes | type == "number") | [.format, .read_bytes, .mark] | @tsv' 2>/dev/null)
  [ "$format" = "$PERSON_ENTRIES_FORMAT" ] || { printf 0; return 0; }
  [ "$(get_transcript_read_mark "$2" "$byte_count")" = "$mark" ] || { printf 0; return 0; }
  printf '%s' "$byte_count"
}

# print_added_person_entries <transcript>: print_person_entries from the found file and what was added since, in a shell
# of its own. Prints nothing before every step has passed; fails when one did not.
print_added_person_entries() (
  transcript=$1
  entries_folder=$(get_person_entries_folder) || exit 1
  reader_dir=$(mktemp -d "$entries_folder/new.XXXXXX" 2>/dev/null) || exit 1
  trap 'rm -rf "$reader_dir"' EXIT
  found_file=$entries_folder/$(printf '%s' "$transcript" | cksum | tr -s ' \t' '-').jsonl
  # Hooks run at the same time and replace the found file, so each works on its own copy and moves the new one into
  # place whole: one that went on reading a file another had just replaced would add the same entries twice.
  cp "$found_file" "$reader_dir/found" 2>/dev/null || : > "$reader_dir/found"
  read_bytes=$(get_transcript_read_byte_count "$reader_dir/found" "$transcript")
  # Copied once, since the transcript can grow while it is read. On macOS `tail -c` copies about 100 times slower than
  # `cat`, so it copies only what was added.
  if [ "$read_bytes" = 0 ]; then
    find "$entries_folder" -maxdepth 1 -name 'new.*' -mmin "+$PERSON_ENTRIES_STALE_MINUTES" -exec rm -rf {} + 2>/dev/null
    : > "$reader_dir/found" && cat "$transcript" > "$reader_dir/added" || exit 1
  else
    tail -c "+$((read_bytes + 1))" "$transcript" > "$reader_dir/added" || exit 1
  fi
  # The last line may still be being written, so it is read now and again next time, never counted as read.
  sed '$d' "$reader_dir/added" > "$reader_dir/counted" && tail -n 1 "$reader_dir/added" > "$reader_dir/last" || exit 1
  read_bytes=$((read_bytes + $(wc -c < "$reader_dir/counted")))
  {
    printf '{"format":%s,"read_bytes":%s,"mark":"%s"}\n' "$PERSON_ENTRIES_FORMAT" "$read_bytes" "$(get_transcript_read_mark "$transcript" "$read_bytes")" \
      && tail -n +2 "$reader_dir/found" \
      && find_person_entries "$reader_dir/counted"
  } > "$reader_dir/updated" || exit 1
  find_person_entries "$reader_dir/last" > "$reader_dir/last-entries" || exit 1
  tail -n +2 "$reader_dir/updated"
  cat "$reader_dir/last-entries"
  mv -f "$reader_dir/updated" "$found_file" || true
)

print_person_entries() {
  [ -r "$1" ] || return 0
  print_added_person_entries "$1" || find_person_entries "$1"
}

#!/usr/bin/env bash
# Tests scripts/lib/person-entries.sh: the entries that can hold the person's words are printed the same as a full
# read of the transcript gives them, a later call reads only what was added, a transcript that is no longer the one
# read before is read again from the start, and a step that fails loses no entry.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
require_jq
reviewer_lib="$(dirname "$tests_dir")/scripts/lib"
# shellcheck source=../scripts/lib/person-entries.sh
. "$reviewer_lib/person-entries.sh"

transcript="$work_dir/session.jsonl"
build_question_entry() { jq -nc --arg id "$1" '{type: "assistant", message: {content: [{type: "text", text: "Which one?"}, {type: "tool_use", name: "AskUserQuestion", id: $id, input: {}}]}}'; }
build_answer_entry() { jq -nc --arg id "$1" --arg answer "$2" '{type: "user", message: {content: [{type: "tool_result", tool_use_id: $id, content: "long repeated question"}]}, toolUseResult: {answers: {"Which one?": $answer}}}'; }
build_queued_entry() { jq -nc --arg text "$1" '{type: "attachment", timestamp: "2099-01-01T00:00:00.000Z", attachment: {type: "queued_command", commandMode: "prompt", prompt: $text}}'; }
mark_as_subagent() { jq -c '.isSidechain = true'; }

# get_typed_messages: the person's messages in the entries on stdin, as the kit's readers find them.
get_typed_messages() { jq -rs -L "$reviewer_lib" 'include "typed-message"; .[] | select(is_typed_message) | typed_texts'; }
# expect_same_as_full_read <label>: the found entries give the readers what the whole transcript gives them.
expect_same_as_full_read() { expect_eq "$1" "$(get_typed_messages < "$transcript")" "$(print_person_entries "$transcript" | get_typed_messages)"; }
get_read_bytes_on_file() { head -n 1 "$KC_PERSON_ENTRIES_DIR"/*.jsonl | jq -r .read_bytes; }
count_lines() { wc -l | tr -d ' '; }

app_lines=$({ typed_entry "Tool loaded."; typed_entry "[Cross-session delivery notice] delivered"; typed_entry "[SYSTEM NOTIFICATION - NOT USER INPUT]"; typed_entry "Tool loaded. Now rename it"; } | get_typed_messages)
expect_eq "the app's own lines are no typed message" "Tool loaded. Now rename it" "$app_lines"

{ typed_entry "fix the checkout"; assistant_entry "ok"; tool_result_entry "typed by nobody"; build_question_entry q1; build_answer_entry q1 "the second one"; relayed_entry "go on"; typed_entry "another agent's words" | mark_as_subagent; build_answer_entry q2 "asked by a subagent" | mark_as_subagent; build_queued_entry "also the cart" | mark_as_subagent; typed_entry "yes, go"; typed_entry "a machine note" | jq -c '.isMeta = true'; typed_entry "a session summary" | jq -c '.isCompactSummary = true'; } > "$transcript"
found=$(print_person_entries "$transcript")
expect_same_as_full_read "first read: the typed messages of the whole transcript"
expect_eq "the question call is kept by its id only" q1 "$(jq -r 'select(.type == "assistant") | .message.content[].id' <<< "$found")"
expect_eq "the answers the person chose are kept, a subagent's question included" $'the second one\nasked by a subagent' "$(jq -r 'select(.toolUseResult.answers) | .toolUseResult.answers[]' <<< "$found")"
expect_eq "a message typed while a turn ran is kept, with its time and marks" "also the cart 2099-01-01T00:00:00.000Z true" "$(jq -r 'select(.type == "attachment") | "\(.attachment.prompt) \(.timestamp) \(.isSidechain)"' <<< "$found")"
expect_not_contains "a tool result's content is left out" "typed by nobody" "$found"
expect_eq "a subagent's prompt keeps the mark the readers judge it by" true "$(grep -F "another agent's words" <<< "$found" | jq .isSidechain)"
expect_eq "a second read prints the same" "$found" "$(print_person_entries "$transcript")"
expect_eq "the folder is private to this user" "$KC_PERSON_ENTRIES_DIR" "$(find "$KC_PERSON_ENTRIES_DIR" -maxdepth 0 -perm 700)"

# Entries already read are not read again: text put into the found file is still there after the transcript grows.
found_file=$(ls "$KC_PERSON_ENTRIES_DIR"/*.jsonl)
typed_entry "only in the found file" >> "$found_file"
typed_entry "and the receipt" >> "$transcript"
found=$(print_person_entries "$transcript" | get_typed_messages)
expect_contains "a later read keeps what it found before" "only in the found file" "$found"
expect_contains "a later read adds what was typed since" "and the receipt" "$found"
expect_eq "every byte before the last line counts as read" "$(($(sed '$d' "$transcript" | wc -c)))" "$(get_read_bytes_on_file)"

# A line still being written.
rm -rf "$KC_PERSON_ENTRIES_DIR"
whole_lines_byte_count=$(($(wc -c < "$transcript")))
last_entry=$(typed_entry "one more thing")
cut_at=40
printf '%s' "${last_entry:0:cut_at}" >> "$transcript"
expect_not_contains "half a line gives nothing" "one more" "$(print_person_entries "$transcript")"
expect_eq "half a line does not count as read" "$whole_lines_byte_count" "$(get_read_bytes_on_file)"
printf '%s' "${last_entry:cut_at}" >> "$transcript"
expect_contains "a whole last line with no newline is read" "one more thing" "$(print_person_entries "$transcript")"
printf '\n' >> "$transcript"
expect_eq "and printed once when its newline comes" 1 "$(print_person_entries "$transcript" | grep -c 'one more thing')"
expect_same_as_full_read "grown in pieces: the typed messages of the whole transcript"

{ typed_entry "a different session"; assistant_entry "ok"; } > "$transcript"
expect_same_as_full_read "a shorter transcript is read from the start"
{ typed_entry "a different session, and a longer one than before it"; for turn in 1 2 3 4 5 6; do assistant_entry "answer $turn"; done; } > "$transcript"
expect_same_as_full_read "other content of a greater length is read from the start"
{ head -n 1 "$found_file" | jq -c '.format = 0'; typed_entry "found by an older filter"; } > "$work_dir/older-format"
mv "$work_dir/older-format" "$found_file"
expect_same_as_full_read "a found file of another format is made again"
: > "$found_file"
expect_same_as_full_read "an empty found file is made again"
# bash runs a command written as an array index where it expects a number, when that variable is set.
jq -nc --arg read_bytes "HOME[\$(touch $work_dir/ran)]" '{format: 1, $read_bytes, mark: ""}' > "$found_file"
expect_same_as_full_read "a found file whose byte count is text is made again"
expect_eq "and that text is not run" "" "$(find "$work_dir" -name ran)"

assistant_entry "nobody typed here" > "$transcript"
expect_eq "a transcript with no person entry prints nothing, not the whole of it" "" "$(print_person_entries "$transcript")"

{ printf 'not json "type":"user"\n'; printf '{"type":"user","message":{"content":[1,"text"]}}\n'; typed_entry "after a broken line"; assistant_entry "ok"; } > "$transcript"
expect_contains "a broken line hides nothing after it" "after a broken line" "$(print_person_entries "$transcript")"
{ typed_entry "before a cut write"; printf 'cut \0 short\n'; typed_entry "after a cut write"; assistant_entry "ok"; } > "$transcript"
expect_eq "a byte that is not text hides nothing around it" $'before a cut write\nafter a cut write' "$(print_person_entries "$transcript" | get_typed_messages)"

# jq reads its input 4 KB at a time, and a character of several bytes can lie across two of those reads.
approval=$'that\xe2\x80\x99s approved'
for padding in $(seq 3990 4100); do typed_entry "$(printf '%*s' "$padding" "")$approval"; done > "$transcript"
assistant_entry "ok" >> "$transcript"
expect_eq "a character that lies across two reads stays whole" 111 "$(print_person_entries "$transcript" | grep -cF "$approval")"

{ typed_entry ""; typed_entry "the approval"; typed_entry ""; assistant_entry "ok"; } > "$transcript"
expect_eq "an empty message still counts as one" "$(get_typed_messages < "$transcript" | count_lines)" "$(print_person_entries "$transcript" | get_typed_messages | count_lines)"

: > "$transcript"
expect_eq "an empty transcript prints nothing" "" "$(print_person_entries "$transcript")"
found_before=$(ls "$KC_PERSON_ENTRIES_DIR")
expect_eq "a transcript that is not there prints nothing and is no failure" 0 "$(print_person_entries "$work_dir/none.jsonl" 2>&1; echo $?)"
expect_eq "and leaves no file" "$found_before" "$(ls "$KC_PERSON_ENTRIES_DIR")"

{ typed_entry "no folder to write in"; assistant_entry "ok"; } > "$transcript"
printf 'a file\n' > "$work_dir/not-a-folder"
expect_eq "with no folder to write in the entries are printed all the same" "no folder to write in" "$(KC_PERSON_ENTRIES_DIR="$work_dir/not-a-folder" print_person_entries "$transcript" | get_typed_messages)"
print_person_entries "$transcript" > /dev/null
typed_entry "planted in the found file" >> "$found_file"
ln -s "$KC_PERSON_ENTRIES_DIR" "$work_dir/linked"
expect_eq "a folder that is a link is not trusted" "no folder to write in" "$(KC_PERSON_ENTRIES_DIR="$work_dir/linked" print_person_entries "$transcript" | get_typed_messages)"

shared_folder=$(cd /tmp && pwd -P)
if [ ! -O "$shared_folder" ]; then
  KC_PERSON_ENTRIES_DIR=$shared_folder print_person_entries "$transcript" > /dev/null
  expect_eq "nothing is kept in a folder of someone else's" "" "$(find "$shared_folder" -maxdepth 1 -name "$(basename "$found_file")")"
fi

# A step that fails: every entry is still printed, and nothing half read is kept for the next call.
# print_on_full_disk: a reader that can write no file of more than 1 KB.
print_on_full_disk() { (ulimit -f 1 && print_person_entries "$transcript") 2>/dev/null; }
# print_with_failing <command> [<file name>]: a reader whose command fails, on every file or on the working file of that
# name, called by a script that does not set pipefail.
print_with_failing() (
  set +o pipefail
  failing_command=$1 failing_file=${2:-}
  # shellcheck disable=SC2329 # the function made below calls it
  fail_or_run() {
    case "${*: -1}" in *"$failing_file") return 2 ;; esac
    command "$failing_command" "$@"
  }
  eval "$failing_command() { fail_or_run \"\$@\"; }"
  print_person_entries "$transcript"
)
rm -rf "$KC_PERSON_ENTRIES_DIR"
long_answer=$(printf '%*s' 4000 "")
{ typed_entry "before the disk filled"; assistant_entry "$long_answer"; typed_entry "typed last"; assistant_entry "ok"; } > "$transcript"
expect_eq "a first read on a full disk prints everything" $'before the disk filled\ntyped last' "$(print_on_full_disk | get_typed_messages)"
expect_eq "a search that fails is a failure, not a transcript with no entries" failed "$(print_with_failing grep > /dev/null && echo passed || echo failed)"
expect_same_as_full_read "and the next read finds them"
{ assistant_entry "$long_answer"; typed_entry "typed after that"; assistant_entry "ok"; } >> "$transcript"
expect_eq "a later read on a full disk prints everything too" $'before the disk filled\ntyped last\ntyped after that' "$(print_on_full_disk | get_typed_messages)"
expect_same_as_full_read "and the next read finds what was added"
typed_entry "the last line" >> "$transcript"
rm -rf "$KC_PERSON_ENTRIES_DIR"
for failing in "grep /counted" "grep /last" "sed /added" "tail /added"; do
  # shellcheck disable=SC2086 # two arguments
  expect_eq "$failing fails: everything is printed" "$(get_typed_messages < "$transcript")" "$(print_with_failing $failing | get_typed_messages)"
done

expect_eq "no working folder is left behind" "" "$(find "$KC_PERSON_ENTRIES_DIR" -name 'new.*')"
mkdir "$KC_PERSON_ENTRIES_DIR/new.stopped" "$KC_PERSON_ENTRIES_DIR/new.running"
touch -t 202001010000 "$KC_PERSON_ENTRIES_DIR/new.stopped"
typed_entry "another session" > "$work_dir/other.jsonl"
print_person_entries "$work_dir/other.jsonl" > /dev/null
expect_eq "a first read clears the folder of a stopped hook, not of a running one" "$KC_PERSON_ENTRIES_DIR/new.running" "$(find "$KC_PERSON_ENTRIES_DIR" -name 'new.*')"

# Hooks of one tool call run at the same time.
rm -rf "$KC_PERSON_ENTRIES_DIR"
for turn in $(seq 1 40); do typed_entry "message $turn"; done > "$transcript"
for reader in 1 2 3 4 5 6; do print_person_entries "$transcript" > "$work_dir/reader-$reader" & done
wait
expect_eq "readers at the same time all print each entry once" 6 "$(grep -c '' "$work_dir"/reader-* | grep -c ':40$')"
expect_eq "and leave one whole found file" 40 "$(print_person_entries "$transcript" | count_lines)"
# print_while_another_reads: just after this reader looked at the found file, the transcript grows and another
# hook reads it and replaces that file.
print_while_another_reads() (
  eval "$(declare -f get_transcript_read_byte_count | sed '1s/get_transcript_read_byte_count/get_real_byte_count/')"
  get_transcript_read_byte_count() {
    get_real_byte_count "$@"
    { typed_entry "message 41"; typed_entry "message 42"; } >> "$transcript"
    # shellcheck disable=SC2016 # the inner shell's own arguments
    bash -c '. "$1" && print_person_entries "$2"' _ "$reviewer_lib/person-entries.sh" "$transcript" > /dev/null
  }
  print_person_entries "$transcript"
)
expect_eq "a reader overtaken by another prints each entry once" 42 "$(print_while_another_reads | count_lines)"
expect_eq "and keeps each entry once" 42 "$(print_person_entries "$transcript" | count_lines)"

finish

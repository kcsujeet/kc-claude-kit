#!/usr/bin/env bash
# The queue of everything asked for while work is under way (kc-process:do-a-task): each item waits until it has a
# verdict, and the whole queue is answered as one batch. An item is a line of feedback-ledger.sh list after the
# approval of the branch's plan, or of its look-back when it has no plan (with none found, after the task), or one added
# from outside the transcript.
#
#   feedback-queue.sh list                  one line per item with no verdict: id, source, text
#   feedback-queue.sh add <source> <text>   an item from outside (a review comment with its URL, a QA row), kept once
#   feedback-queue.sh settle                stdin, a tab-separated line per item: <id> <done|left|answered|not-feedback>
#                                           <the commit or file, or why>. All or nothing.
#   feedback-queue.sh check [--merge]       exit 1 with the items when any is left; --merge leaves out a newest typed
#                                           message that is only a yes to merging
#   feedback-queue.sh annotate              stdin: feedback-ledger.sh list's lines; adds the added items and verdicts
#
# Each takes --transcript <file>, and --dir <checkout> for the branch's plan (default: the current directory). State
# is one file per session under ${KC_QUEUE_DIR:-$HOME/.claude/feedback-queue}. Exits 2 on a usage error or a
# transcript that cannot be read. Needs jq.
set -euo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
queue_dir=${KC_QUEUE_DIR:-$HOME/.claude/feedback-queue}
readonly KEPT_DAYS=60
readonly SHOWN_TEXT_LENGTH=160
readonly ID_HASH_LENGTH=8
readonly TAB=$'\t'
# A newest typed message is a yes to merging when every word of it is one of these.
readonly MERGE_YES_WORDS='yes yep ok okay sure approve go ahead please merge ship it them this that both all the pr prs pull request requests now approved'

usage() {
  echo "usage: $(basename "$0") list | add <source> <text> | settle | check [--merge] | annotate, each with --transcript <file> [--dir <dir>]" >&2
  exit 2
}

# Prints the state file's lines of one kind: "item<TAB>source<TAB>text" or "verdict<TAB>id<TAB>verdict<TAB>reason".
read_state() { [ ! -f "$state_file" ] || awk -F '\t' -v kind="$1" '$1 == kind { sub(/^[^\t]*\t/, ""); print }' "$state_file"; }

# Appends the lines on stdin to the state file in one write, so parallel calls keep every line, and drops the queues
# of old sessions.
append_state() {
  local lines
  lines=$(cat)
  mkdir -p "$queue_dir"
  [ -z "$lines" ] || printf '%s\n' "$lines" >> "$state_file"
  find "$queue_dir" -type f -mtime +"$KEPT_DAYS" -delete
}

# Adds the id and the last verdict (empty when none) to each "source<TAB>text" line on stdin. An id is the first
# $ID_HASH_LENGTH characters of a hash of the two and its count among equal ones, so it stays the same as the transcript
# grows. One git call hashes every line, each from a file of its own.
add_ids_and_verdicts() (
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cat > "$work/items"
  LC_ALL=C awk -v work="$work" '{ path = work "/" NR; print > path; close(path); print path }' "$work/items" \
    | git hash-object --no-filters --stdin-paths > "$work/hashes"
  read_state verdict > "$work/verdicts"
  LC_ALL=C awk -F '\t' -v id_length="$ID_HASH_LENGTH" '
    FILENAME == ARGV[1] { verdict[$1] = $2 ": " $3; next }
    FILENAME == ARGV[2] { hash[FNR] = substr($0, 1, id_length); next }
    { id = hash[FNR] "-" ++count[hash[FNR]]; print id "\t" $0 "\t" verdict[id] }' "$work/verdicts" "$work/hashes" "$work/items"
)

# Every item of the session, "source<TAB>text", the ones added from outside last. Fails when the transcript's cannot
# be listed: a queue that cannot be read is not an empty one.
list_items() {
  local listed
  listed=$(bash "$scripts_dir/feedback-ledger.sh" list "$transcript") || return 2
  [ -z "$listed" ] || cut -f 2,3 <<< "$listed"
  read_state item
}

# The items with no verdict: id, source, text.
list_unsettled() {
  local items
  items=$(list_items) || return 2
  [ -n "$items" ] || return 0
  add_ids_and_verdicts <<< "$items" \
    | approval_words=$(bash "$scripts_dir/process-plan.sh" approval-words --dir "$dir" 2>/dev/null) \
      awk -F '\t' -v OFS='\t' -v is_merge="$is_merge" -v yes_words="$MERGE_YES_WORDS" '
    function to_plain(text) { text = tolower(text); gsub(/^[[:space:]]+|[[:space:]]+$/, "", text); return text }
    function is_yes(text,   words, count, i, found) {
      count = split(text, words, /[[:space:][:punct:][:digit:]]+/)
      for (i = 1; i <= count; i++) if (words[i] != "") { if (!(words[i] in allowed)) return 0; found = 1 }
      return found
    }
    # The approval a reply gives, or "": the whole of it, or the answer chosen, which its line quotes after the question.
    function get_approval(row_number,   words) {
      if (!is_reply[row_number]) return ""
      if (text[row_number] in approval) return text[row_number]
      if (is_answer[row_number]) for (words in approval) if (index(text[row_number], "\"=\"" words "\"")) return words
      return ""
    }
    BEGIN {
      split(yes_words, list, " "); for (i in list) allowed[list[i]] = 1
      approval_count = split(ENVIRON["approval_words"], approvals, "\n")
      for (i = 1; i <= approval_count; i++) approval[to_plain(approvals[i])] = 1
    }
    { row[NR] = $0; text[NR] = to_plain($3); is_answer[NR] = ($2 == "answer"); is_reply[NR] = ($2 == "typed" || is_answer[NR]) }
    $2 == "typed" { newest_typed_row = NR; if (!task_row) task_row = NR }
    # Any approval of the branch starts the queue: its first may be of an earlier session.
    !approval_row && (given = get_approval(NR)) != "" { approval_row = NR; delete approval[given] }
    END {
      if (is_merge && newest_typed_row && is_yes(text[newest_typed_row])) merge_yes_row = newest_typed_row
      for (i = (approval_row ? approval_row : task_row) + 1; i <= NR; i++) {
        given = get_approval(i)
        if (given != "") { delete approval[given]; continue }
        split(row[i], field, "\t")
        if (i != merge_yes_row && field[4] == "") print field[1], field[2], field[3]
      }
    }'
}

run_check() {
  local unsettled
  unsettled=$(list_unsettled) || exit 2
  [ -n "$unsettled" ] || return 0
  echo "$(grep -c . <<< "$unsettled") queued item(s) have no verdict yet:"
  # jq slices by character, so a cut never leaves half of one.
  jq -Rr --argjson shown "$SHOWN_TEXT_LENGTH" 'split("\t") | "  \(.[0])  \(.[1])  \(.[2][0:$shown])"' <<< "$unsettled"
  echo "Do them as one batch, then answer them all in one call (verdicts: done, left, answered, not-feedback):"
  printf "printf '%%s\\\\t%%s\\\\t%%s\\\\n' %s| bash %q settle --transcript %q\n" \
    "$(awk -F '\t' '{ printf "%s done \"<commit, file or why>\" ", $1 }' <<< "$unsettled")" "$scripts_dir/feedback-queue.sh" "$transcript"
  return 1
}

run_settle() {
  local answers="" ids id verdict reason items problems=()
  items=$(list_items) || exit 2
  ids=$(add_ids_and_verdicts <<< "$items" | cut -f 1)
  while IFS="$TAB" read -r id verdict reason || [ -n "$id" ]; do
    [ -n "$id" ] || continue
    grep -qxF -- "$id" <<< "$ids" || problems+=("$id: no such item")
    case "$verdict" in done | left | answered | not-feedback) ;; *) problems+=("$id: '$verdict' is not done, left, answered or not-feedback") ;; esac
    [ -n "${reason//[[:space:]]/}" ] || problems+=("$id: say what was done or why")
    answers+="verdict$TAB$id$TAB$verdict$TAB$reason"$'\n'
  done
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "feedback-queue: nothing written:" >&2
    printf '  %s\n' "${problems[@]}" >&2
    exit 1
  fi
  printf '%s' "$answers" | append_state
}

run_add() {
  local item
  item="$(tr '\t\n' '  ' <<< "$1" | sed 's/ *$//')$TAB$(tr '\t\n' '  ' <<< "$2" | sed 's/ *$//')"
  read_state item | grep -qxF -- "$item" || printf 'item\t%s\n' "$item" | append_state
}

# Keeps the numbered lines it reads, numbers the added items after them, and appends each verdict as a column.
run_annotate() {
  local listed all
  listed=$(cat)
  all=$({ [ -z "$listed" ] || cut -f 2,3 <<< "$listed"; read_state item; })
  [ -n "$all" ] || return 0
  add_ids_and_verdicts <<< "$all" | awk -F '\t' -v OFS='\t' '{ row = "F" NR OFS $2 OFS $3; if ($4 != "") row = row OFS $4; print row }'
}

[ "$#" -ge 1 ] || usage
action=$1
shift
words=() transcript="" dir=. is_merge=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --transcript) [ "$#" -ge 2 ] || usage; transcript=$2; shift 2 ;;
    --dir) [ "$#" -ge 2 ] || usage; dir=$2; shift 2 ;;
    --merge) is_merge=1; shift ;;
    *) words+=("$1"); shift ;;
  esac
done
if [ ! -r "$transcript" ] || ! command -v jq > /dev/null 2>&1; then echo "feedback-queue: cannot read the transcript (--transcript) or find jq" >&2; exit 2; fi
state_file=$queue_dir/$(basename "$transcript" .jsonl)
case "$action${#words[@]}" in
  list0) list_unsettled ;;
  add2) run_add "${words[0]}" "${words[1]}" ;;
  settle0) run_settle ;;
  check0) run_check ;;
  annotate0) run_annotate ;;
  *) usage ;;
esac

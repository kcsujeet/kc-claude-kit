#!/usr/bin/env bash
# Checks a shape file (kc-engineer:shape-the-change): its seventeen boxes §SH1 to §SH17 (the sixteen
# dimensions it grades, in the order of DIMENSIONS below, then the approval) are ticked and answered, each
# dimension line carries evidence this script can see, and the shapes, flag, failure and approval lines have
# the formats the skill's template shows.
#
# A dimension line reads `- [x] §SH<n> <dimension>: <answer> | evidence: <evidence>`, the evidence being one of:
#   search: <read-only command> => <n> hits   a search and its hit count (non-empty output lines); on the existing
#                                             line (§SH2) the command is run again from the repo root and the
#                                             count must match
#   <path>:<line>                             a place in the repo; the file must exist and have that line
#   <n> <what>                                a number, with what was counted or measured
#   n/a: <reason of three or more words>      why the dimension does not apply; a bare n/a fails
# A file whose first line is `trivial: ...` answers only the existing: and scope: lines after it, with the
# same kinds of evidence.
#
# Usage: check-shape.sh <shape-file.md> [--root <repo>] [--findings <file>]
#        check-shape.sh --dimensions
#   --root        the repo searches run in and paths are read from (default: the git top level of the current
#                 folder, else the current folder)
#   --findings    a note-finding.sh file of review findings: a unit with two or more findings needs a
#                 `- reopened: <finding> | <what the shape now says> | approval: "<words>"` line, and a
#                 trivial declaration cannot stand (step 9: the shape is reopened when fixes stack)
#   --dimensions  prints the sixteen dimension names, one per line, and exits 0
# Prints one line per problem and exits 1 when there is any, 0 when the file passes, 2 on a usage
# error or an unreadable file.
set -euo pipefail

script_name=$(basename "$0")
readonly DIMENSIONS="need existing ownership simplicity scale correctness data compatibility performance security failure testability user convention cost-to-keep scope"
usage() { echo "usage: $script_name <shape-file.md> [--root <repo>] [--findings <file>] | $script_name --dimensions" >&2; exit 2; }
if [ "${1:-}" = --dimensions ]; then
  [ "$#" -eq 1 ] || usage
  printf '%s\n' "$DIMENSIONS" | tr ' ' '\n' | sed 's/-/ /g'
  exit 0
fi
[ "$#" -ge 1 ] || usage
shape_file=$1
shift
root=""
findings_file=""
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] || usage
  case "$1" in
    --root) root=$2 ;;
    --findings) findings_file=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[ -r "$shape_file" ] || { echo "$script_name: cannot read $shape_file" >&2; exit 2; }
[ -z "$findings_file" ] || [ -r "$findings_file" ] || { echo "$script_name: cannot read $findings_file" >&2; exit 2; }
[ -n "$root" ] || root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
[ -d "$root" ] || { echo "$script_name: no folder $root" >&2; exit 2; }

box_count=17
dimension_count=16
shapes_box=4
rollout_box=8
failures_box=11
approval_box=17
evidence_file=$(mktemp)
trap 'rm -f "$evidence_file"' EXIT
min_words=4
min_shapes=2
min_reason_words=3
min_approval_words=2

awk_problems=$(awk -v evidence_file="$evidence_file" -v dimension_names="$DIMENSIONS" -v dimension_count="$dimension_count" -v box_count="$box_count" -v shapes_box="$shapes_box" -v rollout_box="$rollout_box" \
  -v failures_box="$failures_box" -v approval_box="$approval_box" -v min_words="$min_words" \
  -v min_shapes="$min_shapes" -v min_reason_words="$min_reason_words" -v min_approval_words="$min_approval_words" '
  function report_problem(text) { print text; problems++ }
  BEGIN { split(dimension_names, dimension_list, " ") }
  function dimension_label(id,   label) { if (id == box_count) return "approval"; label = dimension_list[id]; gsub(/-/, " ", label); return label }
  function trim(text) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", text); return text }
  function count_words(text,   parts) { text = trim(text); if (text == "") return 0; return split(text, parts, /[[:space:]]+/) }
  function is_gap_only(reason,   lowered) {
    lowered = tolower(reason)
    if (lowered !~ /backfill|back-fill|migrat|deploy|data gap|existing (rows|records|data)|old (rows|records|data)|release order|ship order|until the data/) return 0
    if (lowered ~ /customer|pilot|beta|opt-in|opt in|staged|gradual|announce|launch|training|(^|[^a-z])products?([^a-z]|$)|rollout to|early access/) return 0
    return 1
  }
  function check_pick_line(line,   picked, picked_label, pick_reason) {
    if (line == "") { report_problem("§SH" shapes_box ": no \"- pick: <label> <why>\" line"); return }
    picked = line; sub(/^[[:space:]]*- pick:[[:space:]]*/, "", picked)
    picked_label = picked; sub(/[^A-Za-z0-9].*$/, "", picked_label)
    if (!(picked_label in shape_labels)) report_problem("§SH" shapes_box ": the pick must start with the label of a shape above (" picked_label " is not one)")
    pick_reason = picked; sub(/^[A-Za-z0-9]+/, "", pick_reason)
    if (count_words(pick_reason) < min_words) report_problem("§SH" shapes_box ": the pick needs its reason, at least " min_words " words")
  }
  function check_flag_line(line,   flag_text, flag_field_count, parts, change, answer, reason, decider, lowered_decider) {
    flag_text = line
    sub(/^[[:space:]]*- flag:[[:space:]]*/, "", flag_text)
    flag_field_count = split(flag_text, parts, /\|/)
    change = trim(parts[1]); answer = tolower(trim(parts[2])); reason = trim(parts[3]); decider = trim(parts[4])
    if (flag_field_count != 4 || change == "" || answer !~ /^(yes|no)$/ || reason !~ /^[Rr]eason:/ || decider !~ /^[Dd]ecided-by:/) {
      report_problem("§SH" rollout_box ": flag line must read \"- flag: <change> | yes|no | reason: <why> | decided-by: <who>\", got: " line)
      return
    }
    sub(/^[Rr]eason:[[:space:]]*/, "", reason)
    sub(/^[Dd]ecided-by:[[:space:]]*/, "", decider)
    lowered_decider = tolower(decider)
    if (count_words(reason) < min_reason_words) report_problem("§SH" rollout_box ": flag \"" change "\" has no reason of at least " min_reason_words " words")
    if (decider == "" || lowered_decider ~ /^(me|i|claude|agent|assistant|ai|model|self|the agent|n\/a|none|tbd)$/) \
      report_problem("§SH" rollout_box ": flag \"" change "\" needs decided-by naming the person who decided, not the agent")
    if (answer == "yes" && is_gap_only(reason)) \
      report_problem("§SH" rollout_box ": flag \"" change "\" is justified by a data or deploy gap only; a flag is a product rollout decision (who sees it, when). Solve a backfill or deploy order with compatibility and order, or state the product reason")
    flag_lines++
  }
  /^[[:space:]]*$/ { next }
  !started {
    started = 1
    if (tolower($0) ~ /^trivial:/) { trivial = 1; trivial_line = $0 }
  }
  trivial && tolower($0) ~ /^[[:space:]]*(- )?existing:/ { text = $0; sub(/^[^:]*:[[:space:]]*/, "", text); print "trivial-existing\t" trim(text) >> evidence_file; trivial_existing = 1; next }
  trivial && tolower($0) ~ /^[[:space:]]*(- )?scope:/ { text = $0; sub(/^[^:]*:[[:space:]]*/, "", text); print "trivial-scope\t" trim(text) >> evidence_file; trivial_scope = 1; next }
  /^#/ { current_box = 0; next }
  /^[[:space:]]*- \[[ xX]\] §SH[0-9]+([^0-9]|$)/ {
    id = $0
    sub(/^[[:space:]]*- \[[ xX]\] §SH/, "", id)
    sub(/[^0-9].*$/, "", id)
    id += 0
    current_box = id
    seen[id]++
    ticked[id] = ($0 ~ /^[[:space:]]*- \[[xX]\]/)
    head_label = $0
    sub(/^[[:space:]]*- \[[ xX]\] §SH[0-9]+[[:space:]]*/, "", head_label)
    sub(/:.*$/, "", head_label)
    head_label = tolower(trim(head_label))
    if (id >= 1 && id <= box_count && head_label != dimension_label(id)) report_problem("§SH" id ": the box is \"" head_label "\", it grades \"" dimension_label(id) "\"; keep the label from the template")
    answer_text = $0
    sub(/^[[:space:]]*- \[[ xX]\] §SH[0-9]+[^:]*:?/, "", answer_text)
    if (id <= dimension_count && match(answer_text, /\|[[:space:]]*evidence:/)) {
      evidence_text = substr(answer_text, RSTART + RLENGTH)
      answer_text = substr(answer_text, 1, RSTART - 1)
      print id "\t" trim(evidence_text) >> evidence_file
      has_evidence[id] = 1
    }
    box_answers[id] = answer_text
    next
  }
  current_box > 0 {
    box_answers[current_box] = box_answers[current_box] " " $0
    if ($0 ~ /^[[:space:]]*- shape [A-Za-z0-9]+:/) {
      label = $0; sub(/^[[:space:]]*- shape /, "", label); sub(/:.*$/, "", label)
      if (!(label in shape_labels)) { shape_labels[label] = 1; shape_count++ }
    }
    if ($0 ~ /^[[:space:]]*- pick:/) pick_line = $0
    if (current_box == rollout_box && $0 ~ /^[[:space:]]*- flag:/) check_flag_line($0)
    if (current_box == failures_box && $0 ~ /^[[:space:]]*- failure:/) {
      if ($0 ~ /\|[[:space:]]*noticed-by:[[:space:]]*[^[:space:]]/) failure_lines++
      else report_problem("§SH" failures_box ": failure line must read \"- failure: <mode> | noticed-by: <signal>\", got: " $0)
    }
  }
  END {
    if (trivial) {
      lowered_trivial_line = tolower(trivial_line)
      has_all_no_phrases = 1
      if (lowered_trivial_line !~ /no new storage/) { report_problem("trivial: the line must say \"no new storage\""); has_all_no_phrases = 0 }
      if (lowered_trivial_line !~ /no new unit/) { report_problem("trivial: the line must say \"no new unit\""); has_all_no_phrases = 0 }
      if (lowered_trivial_line !~ /no behaviour move|no behavior move/) { report_problem("trivial: the line must say \"no behaviour move\""); has_all_no_phrases = 0 }
      trivial_reason_text = lowered_trivial_line
      gsub(/trivial:|no new storage|no new unit|no behaviou?r move/, "", trivial_reason_text)
      gsub(/[,.:;-]/, " ", trivial_reason_text)
      if (has_all_no_phrases && count_words(trivial_reason_text) < min_words) report_problem("trivial: give the reason in at least " min_words " words after the three \"no\" phrases")
      if (!trivial_existing) report_problem("trivial: also answer \"existing: <evidence>\" (what the codebase already has for this, as a search and its hit count, a path:line, a number or n/a: <reason>)")
      if (!trivial_scope) report_problem("trivial: also answer \"scope: <evidence>\" (what the change touches, as a number, a path:line or n/a: <reason>)")
      exit (problems > 0)
    }
    for (n = 1; n <= box_count; n++) {
      if (!(n in seen)) { report_problem("§SH" n ": missing; copy the box from kc-engineer:shape-the-change and fill it"); continue }
      if (seen[n] > 1) report_problem("§SH" n ": listed " seen[n] " times; keep one")
      if (!ticked[n]) { report_problem("§SH" n ": the box is not ticked; fill it, then tick it"); continue }
      if (n <= dimension_count && !(n in has_evidence)) report_problem("§SH" n ": no \"| evidence: <evidence>\" on the box line: a search and its hit count, a path:line, a number or n/a: <reason of 3 or more words>")
      if (count_words(box_answers[n]) < min_words) report_problem("§SH" n ": the answer is under " min_words " words")
      lowered_answer = tolower(box_answers[n])
      if (lowered_answer ~ /(^|[^a-z])(todo|tbd)([^a-z]|$)/ || lowered_answer ~ /fill in/) report_problem("§SH" n ": unfinished (TODO, TBD or fill in)")
    }
    if ((shapes_box in seen) && shape_count < min_shapes) report_problem("§SH" shapes_box ": compare at least " min_shapes " shapes, as lines \"- shape A: ...\" and \"- shape B: ...\"")
    if (shapes_box in seen) check_pick_line(pick_line)
    if ((rollout_box in seen) && flag_lines == 0) report_problem("§SH" rollout_box ": no flag line; one per change, \"- flag: <change> | yes|no | reason: <why> | decided-by: <who>\"")
    if ((failures_box in seen) && failure_lines == 0) report_problem("§SH" failures_box ": no failure line; \"- failure: <mode> | noticed-by: <signal>\"")
    if ((approval_box in seen) && ticked[approval_box]) {
      approval_text = box_answers[approval_box]
      has_quote = match(approval_text, /"[^"]+"/)
      quoted_words = approval_text
      sub(/^[^"]*"/, "", quoted_words)
      sub(/".*$/, "", quoted_words)
      if (!has_quote || count_words(quoted_words) < min_approval_words) \
        report_problem("§SH" approval_box ": quote the approval words of the person verbatim, at least " min_approval_words " words between double quotes")
    }
    exit (problems > 0)
  }
' "$shape_file") || true

[ -z "$awk_problems" ] || printf '%s\n' "$awk_problems"
problems=$(printf '%s' "$awk_problems" | grep -c . || true)
note_problem() { printf '%s\n' "$1"; problems=$((problems + 1)); }

# True when every pipe segment of search command $1 starts with a read-only program and the command writes
# nothing: no ; & > < backtick or $(, no find -exec/-delete, no git subcommand that changes anything.
is_read_only_search() {
  local command_text=$1 segment program rest
  # shellcheck disable=SC2016
  case "$command_text" in *';'* | *'&'* | *'>'* | *'<'* | *'`'* | *'$('*) return 1 ;; esac
  while IFS= read -r segment; do
    segment=$(printf '%s' "$segment" | sed -E 's/^[[:space:]]+//')
    program=${segment%% *}
    rest=${segment#"$program"}
    case "$program" in
      rg | grep | egrep | fgrep | ls | wc | sort | uniq | head | tail | cut | tr | cat) ;;
      find) case "$rest" in *-exec* | *-delete* | *-ok*) return 1 ;; esac ;;
      git) case "$(printf '%s' "$rest" | sed -E 's/^[[:space:]]+//')" in ls-files* | grep* | log* | diff* | show* | rev-list* | blame*) ;; *) return 1 ;; esac ;;
      *) return 1 ;;
    esac
  done <<< "$(printf '%s' "$command_text" | tr '|' '\n')"
}

# Checks the evidence of box $1 (a number, or trivial-existing, trivial-scope): $2 is its text, $3 is yes when a
# search on it is run again.
check_evidence() {
  local label=$1 text=$2 rerun=$3 reason search_command claimed actual token path line_number file_lines found_location=false
  if [ "$label" -eq "$label" ] 2>/dev/null; then label="§SH$label"; fi
  case "$text" in
    '') note_problem "$label: the evidence is empty"; return ;;
    [Nn]/[Aa]) note_problem "$label: a bare n/a is not evidence: write n/a: <why it does not apply, 3 or more words>"; return ;;
    [Nn]/[Aa]:*)
      reason=${text#*:}
      if [ "$(printf '%s' "$reason" | wc -w | tr -d ' ')" -lt 3 ]; then note_problem "$label: n/a needs a reason of 3 or more words, got: $text"; fi
      return ;;
    search:*)
      if ! [[ "$text" =~ ^search:[[:space:]]*(.+)[[:space:]]+(=\>|-\>)[[:space:]]*([0-9]+)[[:space:]]+hits?[[:space:]]*$ ]]; then
        note_problem "$label: a search reads \"search: <command> => <n> hits\", got: $text"
        return
      fi
      search_command=${BASH_REMATCH[1]}
      claimed=${BASH_REMATCH[3]}
      [ "$rerun" = yes ] || return 0
      if ! is_read_only_search "$search_command"; then
        note_problem "$label: the search is not read-only (start each part with rg, grep, ls, wc, find, git ls-files, git grep or git log; no ; & > < or command substitution): $search_command"
        return
      fi
      actual=$(cd "$root" && bash -c "$search_command" 2>/dev/null < /dev/null | grep -c . || true)
      [ "$actual" = "$claimed" ] || note_problem "$label: run again from the repo root, the search gives $actual hits, not the $claimed claimed: $search_command"
      return ;;
  esac
  while IFS= read -r token; do
    [ -n "$token" ] || continue
    found_location=true
    path=${token%:*}
    line_number=${token##*:}
    case "$path" in /*) ;; *) path=$root/$path ;; esac
    if [ ! -f "$path" ]; then note_problem "$label: $token cites a file that does not exist"; continue; fi
    file_lines=$(wc -l < "$path" | tr -d ' ')
    if [ "$line_number" -lt 1 ] || [ "$line_number" -gt "$((file_lines + 1))" ]; then note_problem "$label: $token cites a line the file does not have ($file_lines lines)"; fi
  done < <(printf '%s' "$text" | grep -Eo '[A-Za-z0-9_./~-]+/[A-Za-z0-9_.-]+:[0-9]+|[A-Za-z0-9_-]+\.[A-Za-z0-9]+:[0-9]+' || true)
  if $found_location; then return 0; fi
  printf '%s' "$text" | grep -Eq '[0-9]' || note_problem "$label: evidence is a search with its hit count, a path:line, a number or n/a: <reason>, got: $text"
}

while IFS=$'\t' read -r evidence_label evidence_text; do
  rerun=no
  case "$evidence_label" in 2 | trivial-existing) rerun=yes ;; esac
  check_evidence "$evidence_label" "$evidence_text" "$rerun"
done < "$evidence_file"

# A fix after a review finding (step 9): a unit with two or more findings reopens the shape.
if [ -n "$findings_file" ]; then
  stacked_units=$(awk -F '\t' 'NF >= 1 && $1 != "" { count[tolower($1)]++ } END { for (unit in count) if (count[unit] >= 2) print unit }' "$findings_file" | grep -c . || true)
  if [ "$stacked_units" -gt 0 ]; then
    if head -n 1 "$shape_file" | grep -qi '^trivial:'; then
      note_problem "findings: $stacked_units unit(s) have two or more review findings, so the change is not trivial: write the shape and compare again"
    fi
    reopened=$(grep -cE '^[[:space:]]*- reopened:[^|]+\|[^|]+\|[[:space:]]*approval:[[:space:]]*"[^"]*[^"[:space:]]+[[:space:]]+[^"[:space:]]+[^"]*"' "$shape_file" || true)
    if [ "$reopened" -lt "$stacked_units" ]; then
      note_problem "findings: $stacked_units unit(s) have two or more review findings and the shape has $reopened reopened line(s): compare the shapes again and add one per unit, \"- reopened: <finding> | <what the shape now says> | approval: \"<the person's words>\"\""
    fi
  fi
fi
[ "$problems" -eq 0 ]

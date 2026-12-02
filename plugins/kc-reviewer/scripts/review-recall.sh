#!/usr/bin/env bash
# Recall benchmark for the review: how many of the findings a set of known cases should produce did a
# review's verdict blocks actually name. It never calls a model and needs no key: a person runs the
# review locally on each case, saves its verdict blocks, scores them with `score` and commits the
# result with `record`; CI only checks the committed record (`check-record`), so the score cannot
# drop unnoticed and no secret is needed there.
#
# A case is a folder in the cases directory:
#   <cases>/<case>/review.diff    the diff to review
#   <cases>/<case>/expected.tsv   one line per finding the review must make:
#                                 <path>:<line><TAB><one-line class of the mistake>
#                                 (<line> is the line in the new file, and an added line of review.diff)
# A review's verdict folder holds one folder per case with the topic blocks the reviewer wrote for it
# (the same TOPIC:/STATUS:/BOXES:/FINDINGS: blocks verify-topic-blocks.sh reads):
#   <verdicts>/<case>/*.txt
# A finding is a bullet under FINDINGS: or a FAIL box, that names <path>:<line> (or <path>:L<line>).
# An expected finding is matched when a finding names its path within --window lines (default 3) of it.
#
# Usage:
#   review-recall.sh validate <cases>
#       Every case has a diff and expected findings, and each expected location is an added line of
#       its diff. Prints a line per problem and exits 1.
#   review-recall.sh score <cases> <verdicts> [--window <n>] [--min <percent>]
#       Prints `case<TAB>expected<TAB>matched` per case, `miss<TAB>case<TAB>path:line<TAB>class` per
#       expected finding no verdict matched, and `recall: <matched>/<expected> (<percent>%)`. A case with
#       no verdict folder misses all of its findings. With --min, exits 1 under that percent.
#   review-recall.sh record <cases> <verdicts> <score-file> [--window <n>]
#       Scores and writes the committed score file: the hash of the cases, the window, a line per case
#       and the recall. Run it locally after a review run, and commit the file.
#   review-recall.sh check-record <cases> <score-file> [--base <ref>] [--verdicts <dir>]
#       What CI runs, with no model and no key. Fails when: the cases are invalid; the score file's case
#       hash is not the cases' (a case changed with no new run); its per-case expected counts are not the
#       cases'; with --verdicts, scoring that folder gives another score than the file says; with --base,
#       the file at that ref has a higher recall than this one (the score dropped), or the file is gone.
#       With no score file here and none at the base ref, prints a note and passes: no run is recorded yet.
#   review-recall.sh help
# Exits 0 when fine, 1 on a problem, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
usage() {
  awk '/^# Usage:/ { show = 1; next } show && /^# Exits/ { print substr($0, 3); exit } show { sub(/^# ?/, ""); print }' "$0" >&2
  exit 2
}

readonly DEFAULT_WINDOW=3
readonly LOCATION_PATTERN='([A-Za-z0-9_./-]+\.[A-Za-z0-9]+|[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)+):L?[0-9]+'

# Prints the cases' names, one per line.
list_cases() {
  local case_dir
  for case_dir in "$1"/*/; do
    [ -d "$case_dir" ] || continue
    basename "$case_dir"
  done
}

# Prints path:line of every line the diff $1 adds, in the new file's numbering.
added_lines() {
  awk '
    /^\+\+\+ / { path = $0; sub(/^\+\+\+ (b\/)?/, "", path); next }
    /^--- / { next }
    /^@@/ { if (match($0, /\+[0-9]+/)) n = substr($0, RSTART + 1, RLENGTH - 1) + 0; next }
    /^\+/ { print path ":" n; n++; next }
    /^-/ || /^\\/ { next }
    /^ / { n++ }
  ' "$1"
}

# A hash of every file of the cases, names and contents: it changes when any case does.
cases_hash() {
  local file
  while IFS= read -r file; do
    printf '%s\n' "$file"
    cat "$1/$file"
  done < <(cd "$1" && find . -type f | sed 's|^\./||' | LC_ALL=C sort) | git hash-object --stdin
}

validate_cases() {
  local cases=$1 problems=0 case_name case_dir expected_count location line_text
  [ -d "$cases" ] || { echo "$script_name: no cases directory $cases" >&2; exit 2; }
  [ -n "$(list_cases "$cases")" ] || { echo "$cases: no cases"; return 1; }
  while IFS= read -r case_name; do
    case_dir=$cases/$case_name
    if [ ! -s "$case_dir/review.diff" ]; then echo "$case_name: no review.diff"; problems=$((problems + 1)); continue; fi
    if [ ! -s "$case_dir/expected.tsv" ]; then echo "$case_name: no expected.tsv"; problems=$((problems + 1)); continue; fi
    added_lines "$case_dir/review.diff" > "$work/added.txt"
    expected_count=0
    while IFS=$'\t' read -r location line_text; do
      [ -n "$location" ] || continue
      expected_count=$((expected_count + 1))
      printf '%s' "$location" | grep -Eqx "$LOCATION_PATTERN" || { echo "$case_name: expected location '$location' is not path:line"; problems=$((problems + 1)); continue; }
      grep -qxF -- "$location" "$work/added.txt" || { echo "$case_name: expected $location is not a line review.diff adds"; problems=$((problems + 1)); }
      [ -n "$line_text" ] || { echo "$case_name: expected $location has no class (a one-line description after a tab)"; problems=$((problems + 1)); }
    done < "$case_dir/expected.tsv"
    [ "$expected_count" -gt 0 ] || { echo "$case_name: expected.tsv lists no finding"; problems=$((problems + 1)); }
  done < <(list_cases "$cases")
  [ "$problems" -eq 0 ]
}

# Prints `path<TAB>line` for each finding the verdict files of folder $1 name.
findings_of() {
  local folder=$1
  [ -d "$folder" ] || return 0
  LC_ALL=C awk '
    FNR == 1 { in_findings = 0 }
    /^(TOPIC|SCOPE):/ { in_findings = 0; next }
    /^(STATUS|BOXES):/ { in_findings = 0; next }
    /^FINDINGS:/ { in_findings = 1; next }
    { is_finding = (in_findings && /^[[:space:]]*- /) || /^[[:space:]]*- \[FAIL\]/ }
    is_finding && !/^[[:space:]]*- (none|None)/ {
      rest = $0
      while (match(rest, "([A-Za-z0-9_./-]+\\.[A-Za-z0-9]+|[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)+):L?[0-9]+")) {
        location = substr(rest, RSTART, RLENGTH)
        rest = substr(rest, RSTART + RLENGTH)
        line = location; sub(/^.*:L?/, "", line)
        path = location; sub(/:L?[0-9]+$/, "", path); sub(/^\.\//, "", path)
        printf "%s\t%s\n", path, line
      }
    }
  ' "$folder"/* 2>/dev/null || true
}

# score_cases <cases> <verdicts> <window>: writes `case<TAB>expected<TAB>matched` lines to $work/scores.txt
# and `case<TAB>path:line<TAB>class` of each miss to $work/misses.txt.
score_cases() {
  local cases=$1 verdicts=$2 window=$3 case_name location line_text path line expected matched
  : > "$work/scores.txt"
  : > "$work/misses.txt"
  while IFS= read -r case_name; do
    findings_of "$verdicts/$case_name" > "$work/findings.txt"
    expected=0
    matched=0
    while IFS=$'\t' read -r location line_text; do
      [ -n "$location" ] || continue
      expected=$((expected + 1))
      path=${location%:*}
      line=${location##*:}
      if awk -F '\t' -v path="$path" -v line="$line" -v window="$window" '$1 == path { distance = $2 - line; if (distance < 0) distance = -distance; if (distance <= window) found = 1 } END { exit !found }' "$work/findings.txt"; then
        matched=$((matched + 1))
      else
        printf '%s\t%s\t%s\n' "$case_name" "$location" "$line_text" >> "$work/misses.txt"
      fi
    done < "$cases/$case_name/expected.tsv"
    printf '%s\t%s\t%s\n' "$case_name" "$expected" "$matched" >> "$work/scores.txt"
  done < <(list_cases "$cases")
}

# Prints `<matched>/<expected>` summed over the score lines of file $1.
totals() {
  awk -F '\t' '{ expected += $2; matched += $3 } END { printf "%d/%d", matched, expected }' "$1"
}

percent_of() {
  awk -v fraction="$1" 'BEGIN { split(fraction, parts, "/"); printf "%.1f", (parts[2] ? 100 * parts[1] / parts[2] : 0) }'
}

print_score() {
  local total
  cat "$work/scores.txt"
  sed 's/^/miss\t/' "$work/misses.txt"
  total=$(totals "$work/scores.txt")
  printf 'recall: %s (%s%%)\n' "$total" "$(percent_of "$total")"
}

# Parses --window and --min from the arguments left after the positional ones.
parse_options() {
  window=$DEFAULT_WINDOW
  min_percent=""
  while [ "$#" -gt 0 ]; do
    [ "$#" -ge 2 ] || usage
    case "$1" in
      --window) window=$2 ;;
      --min) min_percent=$2 ;;
      *) usage ;;
    esac
    shift 2
  done
  printf '%s' "$window" | grep -Eqx '[0-9]+' || usage
  [ -z "$min_percent" ] || printf '%s' "$min_percent" | grep -Eqx '[0-9]+(\.[0-9]+)?' || usage
}

# Prints the recall fraction of score file $1 (`recall=<matched>/<expected>`).
recall_of_file() { sed -n 's/^recall=//p' "$1" | head -n 1; }

# True when fraction $1 is below fraction $2 (cross-multiplied, so no rounding).
is_below() {
  awk -v a="$1" -v b="$2" 'BEGIN { split(a, x, "/"); split(b, y, "/"); exit !(x[2] > 0 && y[2] > 0 && x[1] * y[2] < y[1] * x[2]) }'
}

write_score_file() {
  local cases=$1 window=$2
  echo "# review-recall.sh record: committed score of a local review run; review-recall.sh check-record reads it in CI"
  printf 'cases_hash=%s\nwindow=%s\n' "$(cases_hash "$cases")" "$window"
  cat "$work/scores.txt"
  printf 'recall=%s\n' "$(totals "$work/scores.txt")"
}

check_record() {
  local cases=$1 score_file=$2 base="" verdicts="" record_hash record_window rel_path base_text problems=0 case_name recorded_expected expected_now
  shift 2
  while [ "$#" -gt 0 ]; do
    [ "$#" -ge 2 ] || usage
    case "$1" in
      --base) base=$2 ;;
      --verdicts) verdicts=$2 ;;
      *) usage ;;
    esac
    shift 2
  done
  validate_cases "$cases" || exit 1
  base_text=""
  if [ -n "$base" ]; then
    rel_path=$(git -C "$(dirname "$score_file")" rev-parse --show-prefix 2>/dev/null || true)$(basename "$score_file")
    base_text=$(git -C "$(dirname "$score_file")" show "$base:$rel_path" 2>/dev/null || true)
  fi
  if [ ! -f "$score_file" ]; then
    if [ -n "$base_text" ]; then echo "$score_file: the recorded score at $base is gone"; exit 1; fi
    echo "$score_file: no recorded run yet, so nothing to compare: run the review on the cases locally and use $script_name record"
    exit 0
  fi
  record_hash=$(sed -n 's/^cases_hash=//p' "$score_file" | head -n 1)
  record_window=$(sed -n 's/^window=//p' "$score_file" | head -n 1)
  if [ "$record_hash" != "$(cases_hash "$cases")" ]; then
    echo "$score_file: the cases changed since the recorded run (hash $record_hash): run the review on them again and use $script_name record"
    problems=$((problems + 1))
  fi
  while IFS=$'\t' read -r case_name recorded_expected _; do
    [ -d "$cases/$case_name" ] || { echo "$score_file: records case $case_name, which is not in $cases"; problems=$((problems + 1)); continue; }
    expected_now=$(grep -c . "$cases/$case_name/expected.tsv" || true)
    [ "$recorded_expected" = "$expected_now" ] || { echo "$score_file: $case_name expects $recorded_expected findings, the case lists $expected_now"; problems=$((problems + 1)); }
  done < <(grep -E '^[^#=[:space:]]+'$'\t''[0-9]+'$'\t''[0-9]+$' "$score_file" || true)
  while IFS= read -r case_name; do
    grep -q "^$case_name"$'\t' "$score_file" || { echo "$score_file: has no line for case $case_name"; problems=$((problems + 1)); }
  done < <(list_cases "$cases")
  if [ -n "$verdicts" ]; then
    score_cases "$cases" "$verdicts" "${record_window:-$DEFAULT_WINDOW}"
    if [ "$(totals "$work/scores.txt")" != "$(recall_of_file "$score_file")" ]; then
      echo "$score_file: says recall $(recall_of_file "$score_file"), but scoring $verdicts gives $(totals "$work/scores.txt")"
      problems=$((problems + 1))
    fi
  fi
  if [ -n "$base_text" ]; then
    printf '%s\n' "$base_text" > "$work/base-score.txt"
    if is_below "$(recall_of_file "$score_file")" "$(recall_of_file "$work/base-score.txt")"; then
      echo "$score_file: recall dropped from $(recall_of_file "$work/base-score.txt") at $base to $(recall_of_file "$score_file")"
      problems=$((problems + 1))
    fi
  fi
  [ "$problems" -eq 0 ] || exit 1
  echo "recorded recall $(recall_of_file "$score_file") holds"
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
case "${1:-}" in
  help | --help | -h) awk '/^# Recall benchmark/ { show = 1 } show && /^set -euo/ { exit } show { sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
  validate) [ "$#" -eq 2 ] || usage; validate_cases "$2" ;;
  score)
    [ "$#" -ge 3 ] || usage
    cases=$2; verdicts=$3; shift 3
    parse_options "$@"
    validate_cases "$cases" || exit 1
    score_cases "$cases" "$verdicts" "$window"
    print_score
    if [ -n "$min_percent" ] && awk -v got="$(percent_of "$(totals "$work/scores.txt")")" -v min="$min_percent" 'BEGIN { exit !(got < min) }'; then exit 1; fi ;;
  record)
    [ "$#" -ge 4 ] || usage
    cases=$2; verdicts=$3; score_file=$4; shift 4
    parse_options "$@"
    validate_cases "$cases" || exit 1
    score_cases "$cases" "$verdicts" "$window"
    write_score_file "$cases" "$window" > "$score_file"
    echo "recorded: $score_file ($(totals "$work/scores.txt"))" ;;
  check-record) [ "$#" -ge 3 ] || usage; shift; check_record "$@" ;;
  *) usage ;;
esac

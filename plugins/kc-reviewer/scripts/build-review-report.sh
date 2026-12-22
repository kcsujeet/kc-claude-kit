#!/usr/bin/env bash
# Prints the part of a code review's report a script can hold: the head and verdict line, the Skeptic:, Bugs 1:,
# Bugs 2: and Rules: findings, and the Dropped: lines. The session writes only what needs judgment around it (the
# title, Does it work, Approach, QA, Overall), so no finding is lost, reworded or merged on the way from a
# reviewer's report to this one (kc-reviewer:code-review Step 4).
#
# Usage: build-review-report.sh <round-dir>
#
#   <round-dir>  A round check-review-round.sh closed: verdicts/, meta.env, skeptic.txt (when there is one), and an
#                optional dropped.txt: one line per finding left out of the report, `<path>:<line><TAB><reason>`, the
#                reason three or more words.
#
# A line both bug reviewers cite is printed once with both texts, marked (found by both). Prints the report part and exits 0; prints
# one line per problem and exits 1; 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/findings.sh
. "$scripts_dir/lib/findings.sh"
[ "$#" -eq 1 ] || { echo "usage: $script_name <round-dir>" >&2; exit 2; }
round_dir=$1
[ -d "$round_dir/verdicts" ] || { echo "$script_name: no verdicts/ folder in $round_dir" >&2; exit 2; }
grep -qs '^SOURCE: check-review-round.sh' "$round_dir/verdicts/verification.txt" \
  || { echo "no report: close the round with check-review-round.sh first"; exit 1; }

head_sha=$(sed -n 's/^HEAD_SHA=//p' "$round_dir/meta.env" 2>/dev/null | head -n 1 | tr -d "'")
dropped_file=$round_dir/dropped.txt
[ -f "$dropped_file" ] || dropped_file=/dev/null

reports=()
while IFS= read -r report; do reports+=("$report"); done < <(list_round_reports "$round_dir")

# The rows go after dropped.txt: awk reads the drops first.
list_merged_findings ${reports[@]+"${reports[@]}"} | awk -F '\t' -v head_sha="${head_sha:0:7}" -v dropped_path="$dropped_file" '
  function trim(text) { sub(/^[[:space:]]+/, "", text); sub(/[[:space:]]+$/, "", text); return text }
  FILENAME == dropped_path {
    if (trim($0) == "" || $0 ~ /^#/) next
    place = trim($1); gsub(/`/, "", place); sub(/:L/, ":", place); reason = trim($2)
    if (place !~ /:[0-9]+$/) { problem[++problems] = "dropped.txt: \"" $0 "\" names no path:line"; next }
    if (split(reason, words, /[[:space:]]+/) < 3) { problem[++problems] = "dropped.txt: " place " has no reason of three or more words"; next }
    drop_reason[place] = reason; drop_order[++drops] = place; next
  }
  {
    name = $1; sub(/^.*\//, "", name); sub(/\.txt$/, "", name)
    count++
    group[count] = name; severity[count] = $2; place_of[count] = $3 ":" $4; topic[count] = $5; text[count] = $6; both[count] = $7 == "both"
  }
  END {
    split("skeptic bugs-1 bugs-2 rules", order, " ")
    split("Skeptic;Bugs 1;Bugs 2;Rules", heading, ";")
    for (n = 1; n <= count; n++) {
      key = place_of[n]; shown = key; sub(/:[0-9]+$/, "", shown); line_number = key; sub(/.*:/, "", line_number)
      shown = "`" shown ":L" line_number "`" (topic[n] == "" ? "" : " (" topic[n] ")")
      if (key in drop_reason) { dropped_seen[key] = 1; dropped_line[++dropped_lines] = "Dropped: " shown " " text[n] " Reason: " drop_reason[key] "."; continue }
      label = (topic[n] == "naming" || topic[n] == "clarity") ? " (non-blocking)" : ""
      lines[group[n]] = lines[group[n]] "- " severity[n] " " shown ": " text[n] (both[n] ? " (found by both)" : "") label "\n"
      kept++
    }
    for (d = 1; d <= drops; d++) if (!(drop_order[d] in dropped_seen)) problem[++problems] = "dropped.txt: " drop_order[d] " names no finding of this round"
    if (problems) { for (p = 1; p <= problems; p++) print problem[p]; exit 1 }
    print "**Head:** `" head_sha "` · **Verdict:** " (kept ? "❌ FAILED (" kept " finding(s))" : "✅ PASSED")
    for (i = 1; i <= 4; i++) if (order[i] in lines) printf "\n**%s:**\n%s", heading[i], lines[order[i]]
    if (dropped_lines) { print ""; for (d = 1; d <= dropped_lines; d++) print dropped_line[d] }
  }
' "$dropped_file" -

#!/usr/bin/env bash
# Prints the part of a code review's report a script can hold: the head and verdict line, the topic
# status table, every finding the topics confirmed with the box ids that fail on its line, and the
# findings dropped on purpose, and the skeptic's findings (<round-dir>/skeptic.txt, when there is one), which fail it too. The session writes only what needs judgment around it (the title,
# Does it work, Approach, Checklist, Overall), so no finding is lost, reworded or merged on the way
# from a topic's block to the report (kc-reviewer:code-review Step 4).
#
# Usage: build-review-report.sh [--later-round] [--topics <a,b,...>] <round-dir> <repo-root>
#
#   <round-dir>   The review round: verdicts/ (one block per topic, scope.txt), meta.env, and an
#                 optional dropped.txt: one line per finding left out of the report,
#                 `<path>:<line><TAB><reason>`, the reason three or more words.
#   <repo-root>   The repo the round reviewed.
#   --later-round, --topics are passed to verify-topic-blocks.sh.
#
# verify-topic-blocks.sh runs first; while it prints a problem, no report is built, and its passing
# output is saved as verdicts/verification.txt, the round's verification record. A finding's box
# ids are the FAIL boxes of its topic that cite its path:line (or the topic's one FAIL box); a
# finding no FAIL box names, or a dropped.txt line that names no finding or gives no reason, is a
# problem too. A topic whose findings were all dropped shows as PASS.
#
# Prints the report part and exits 0; prints one line per problem and exits 1; 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
scripts_dir=$(cd "$(dirname "$0")" && pwd)
verify_args=()
while [ "$#" -gt 0 ]; do
  case $1 in
    --later-round) verify_args+=("$1"); shift ;;
    --topics) [ "$#" -ge 2 ] || { echo "usage: $script_name [--later-round] [--topics <a,b,...>] <round-dir> <repo-root>" >&2; exit 2; }
      verify_args+=("$1" "$2"); shift 2 ;;
    *) break ;;
  esac
done
[ "$#" -eq 2 ] || { echo "usage: $script_name [--later-round] [--topics <a,b,...>] <round-dir> <repo-root>" >&2; exit 2; }
round_dir=$1
repo_root=$2
[ -d "$round_dir/verdicts" ] || { echo "$script_name: no verdicts/ folder in $round_dir" >&2; exit 2; }

verification=$(bash "$scripts_dir/verify-topic-blocks.sh" ${verify_args[@]+"${verify_args[@]}"} "$round_dir" "$repo_root") || {
  printf '%s\n' "$verification"
  echo "no report: fix every line verify-topic-blocks.sh prints above, then run $script_name again"
  exit 1
}

# The passing output is the round's verification record; a judge's REVIEWER: stamp on it is kept.
verification_file=$round_dir/verdicts/verification.txt
if [ "$(grep -v '^REVIEWER:' "$verification_file" 2>/dev/null || true)" != "$verification" ]; then
  printf '%s\n' "$verification" > "$verification_file"
fi

head_sha=$(sed -n 's/^HEAD_SHA=//p' "$round_dir/meta.env" 2>/dev/null | head -n 1)
dropped_file=$round_dir/dropped.txt
[ -f "$dropped_file" ] || dropped_file=/dev/null

topic_files=()
for verdict_file in "$round_dir"/verdicts/*.txt; do
  grep -q '^TOPIC:' "$verdict_file" || continue
  grep -qx 'TOPIC: verification' "$verdict_file" && continue
  topic_files+=("$verdict_file")
done

# shellcheck source=lib/box-id.sh
. "$scripts_dir/lib/box-id.sh"

awk -v box_id_pattern="$BOX_ID_PATTERN" -v head_sha="${head_sha:0:7}" -v scope_file="$round_dir/verdicts/scope.txt" -v skeptic_file="$round_dir/skeptic.txt" '
  function trim(text) { sub(/^[[:space:]]+/, "", text); sub(/[[:space:]]+$/, "", text); return text }
  function base_name(path) { sub(/.*\//, "", path); return path }
  # "src/a.ts:4@abc", "`src/a.ts:L4`" -> "a.ts:4"; "" when the text holds no path:line.
  function location_key(text) {
    if (!match(text, /[A-Za-z0-9_.\/@-]+\.[A-Za-z0-9]+:L?[0-9]+/)) return ""
    text = substr(text, RSTART, RLENGTH); sub(/:L/, ":", text)
    return base_name(text)
  }
  function cites(text, key,   rest, found) {
    rest = text
    while (match(rest, /[A-Za-z0-9_.\/@-]+\.[A-Za-z0-9]+:L?[0-9]+/)) {
      found = substr(rest, RSTART, RLENGTH); sub(/:L/, ":", found)
      if (base_name(found) == key) return 1
      rest = substr(rest, RSTART + RLENGTH)
    }
    return 0
  }
  FILENAME == dropped_path {
    line = $0; if (trim(line) == "" || line ~ /^#/) next
    split(line, fields, "\t"); key = location_key(fields[1]); reason = trim(fields[2])
    if (key == "") { problem[++problems] = "dropped.txt: \"" line "\" names no path:line"; next }
    if (split(reason, words, /[[:space:]]+/) < 3) { problem[++problems] = "dropped.txt: " key " has no reason of three or more words"; next }
    drop_reason[key] = reason; drop_order[++drops] = key; next
  }
  FNR == 1 { topic = ""; section = "" }
  /^TOPIC:/ { topic = trim(substr($0, 7)); sub(/[[:space:]]*\(.*$/, "", topic); topics[topic] = 1; next }
  /^STATUS:/ { status[topic] = trim(substr($0, 8)); next }
  /^BOXES:/ { section = "boxes"; next }
  /^FINDINGS:/ { section = "findings"; next }
  /^[A-Z][A-Z ]*:/ { section = ""; next }
  # A box id is read with or without its §, as verify-topic-blocks.sh accepts it, and shown with it.
  section == "boxes" && match($0, "^- \\[FAIL\\] (§)?" box_id_pattern) {
    failed_box_id = substr($0, RSTART, RLENGTH); sub(/^- \[FAIL\] (§)?/, "§", failed_box_id)
    box_count[topic]++; box_id[topic, box_count[topic]] = failed_box_id; box_text[topic, box_count[topic]] = $0; next
  }
  section == "findings" && /^- (🔴|🟠|🟡)/ {
    line = substr($0, 3); severity = line; sub(/ .*/, "", severity)
    rest = trim(substr(line, length(severity) + 1))
    key = location_key(rest)
    if (key == "") { problem[++problems] = "TOPIC: " topic ": a finding with no path:line: " substr($0, 1, 100); next }
    match(rest, /[A-Za-z0-9_.\/@-]+\.[A-Za-z0-9]+:L?[0-9]+(@[0-9a-f]+)?`?:?/)
    shown = substr(rest, RSTART, RLENGTH); text = trim(substr(rest, RSTART + RLENGTH))
    gsub(/[`:]+$/, "", shown); sub(/@[0-9a-f]+$/, "", shown); sub(/^`/, "", shown)
    path = shown; sub(/:L?[0-9]+$/, "", path); line_number = shown; sub(/.*:L?/, "", line_number)
    finding_count[topic]++; n = finding_count[topic]
    finding_key[topic, n] = key; finding_severity[topic, n] = severity
    finding_place[topic, n] = path ":L" line_number; finding_text[topic, n] = text
    next
  }
  END {
    split("naming clarity structure simplicity datetime react rails i18n testing correctness security performance type-safety error-handling dependencies project-conventions", order, " ")
    for (i = 1; i in order; i++) { listed[order[i]] = 1; shown_topics[++shown_count] = order[i] }
    for (name in topics) if (!(name in listed)) shown_topics[++shown_count] = name
    for (t = 1; t <= shown_count; t++) {
      name = shown_topics[t]; kept[name] = 0
      for (n = 1; n <= finding_count[name]; n++) {
        key = finding_key[name, n]; ids = ""
        for (b = 1; b <= box_count[name]; b++) if (cites(box_text[name, b], key) && index(" " ids ",", " " box_id[name, b] ",") == 0) ids = ids (ids == "" ? "" : ", ") box_id[name, b]
        if (ids == "" && box_count[name] == 1) ids = box_id[name, 1]
        if (ids == "") { problem[++problems] = "TOPIC: " name ": no FAIL box cites " finding_place[name, n] ": the reviewer names the finding'"'"'s path:line in the box that fails"; continue }
        finding_ids[name, n] = ids
        if (key in drop_reason) { dropped_seen[key] = 1; dropped_line[++dropped_lines] = "Dropped: `" finding_place[name, n] "` (" ids ") " finding_text[name, n] " Reason: " drop_reason[key] "."; continue }
        label = (name == "naming" || name == "clarity") ? " (non-blocking)" : ""
        text = finding_text[name, n]
        if (label != "" && text ~ /\(fails safe\)\.?$/) { sub(/[[:space:]]*\(fails safe\)\.?$/, "", text); label = label " (fails safe)" }
        kept_line[name, ++kept[name]] = "- " finding_severity[name, n] " `" finding_place[name, n] "` (" ids "): " text label
      }
    }
    for (d = 1; d <= drops; d++) if (!(drop_order[d] in dropped_seen)) problem[++problems] = "dropped.txt: " drop_order[d] " names no finding of this round"
    if (problems) { for (p = 1; p <= problems; p++) print problem[p]; exit 1 }

    scope_fails = 0
    while ((getline scope_line < scope_file) > 0) if (scope_line ~ /^- \[FAIL\]/) scope_fails++
    # The skeptic block (kc-reviewer:skeptic): each line under FINDINGS: other than "- none" is a finding.
    skeptic_count = 0; in_skeptic_findings = 0
    while ((getline skeptic_line < skeptic_file) > 0) {
      if (skeptic_line ~ /^FINDINGS:/) { in_skeptic_findings = 1; continue }
      if (skeptic_line ~ /^[A-Z][A-Z ]*:/) { in_skeptic_findings = 0; continue }
      if (in_skeptic_findings && skeptic_line ~ /^- / && trim(skeptic_line) != "- none") skeptic_finding[++skeptic_count] = skeptic_line
    }
    failing = 0
    for (t = 1; t <= shown_count; t++) if (kept[shown_topics[t]] > 0) failing++
    verdict = (failing == 0 && scope_fails == 0 && skeptic_count == 0) ? "✅ PASSED" : "❌ FAILED (" failing " topic(s) failing" (skeptic_count ? ", " skeptic_count " skeptic finding(s)" : "") (scope_fails ? ", " scope_fails " scope box(es) FAIL" : "") ")"
    print "**Head:** `" head_sha "` · **Verdict:** " verdict
    print ""
    print "**Topic status:**"
    print "| Topic | Status |"
    print "|---|---|"
    for (t = 1; t <= shown_count; t++) {
      name = shown_topics[t]
      if (!(name in topics)) cell = "⚪ N/A"
      else if (kept[name] > 0) cell = "❌ FAIL"
      else if (status[name] == "PASS (N/A)") cell = "⚪ N/A"
      else cell = "✅ PASS"
      print "| " name " | " cell " |"
    }
    print "| verification | ✅ PASS |"
    for (t = 1; t <= shown_count; t++) {
      name = shown_topics[t]; if (kept[name] == 0) continue
      print ""; print "**" toupper(substr(name, 1, 1)) substr(name, 2) ":**"
      for (k = 1; k <= kept[name]; k++) print kept_line[name, k]
    }
    if (skeptic_count) { print ""; print "**Skeptic:**"; for (k = 1; k <= skeptic_count; k++) print skeptic_finding[k] }
    if (dropped_lines) { print ""; for (d = 1; d <= dropped_lines; d++) print dropped_line[d] }
  }
' dropped_path="$dropped_file" "$dropped_file" ${topic_files[@]+"${topic_files[@]}"}

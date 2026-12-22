# shellcheck shell=bash
# The one finding bullet every review script reads and writes. Sourced, never executed.
#
#   - <🔴|🟠|🟡> <path>:<line> (<topic>): <what goes wrong and when>. <fix>
#
# The location may be in backticks, its line written L12, with @<sha> after it; (<topic>) may be left out.
# Any other line in the list is bad, so no finding drops out unread: only an indented continuation with no
# severity mark, and unmarked text after the blank line that ends the list, are allowed.

# shellcheck disable=SC2016 # awk, not shell
readonly FINDINGS_AWK='
  FNR == 1 { in_findings = 0 }
  /^FINDINGS:/ { in_findings = 1; listed = 0; ended = 0; next }
  !in_findings { next }
  { marked = /🔴|🟠|🟡/ }
  /^[A-Z][A-Z ]*:/ && !marked { in_findings = 0; next }
  /^[[:space:]]*$/ { if (listed) ended = 1; next }
  /^- none\.?[[:space:]]*$/ { listed = 1; next }
  !/^- / { if (marked || (!ended && !/^[[:space:]]/)) print "bad\t" FILENAME "\t" $0; next }
  {
    listed = 1
    severity = $2; place = $3
    gsub(/`/, "", place); sub(/:$/, "", place); sub(/@[0-9a-f]+$/, "", place)
    if ((severity != "🔴" && severity != "🟠" && severity != "🟡") || place !~ /^.+:L?[0-9]+$/) {
      print "bad\t" FILENAME "\t" $0; next
    }
    path = place; sub(/:L?[0-9]+$/, "", path); sub(/^(\.\/)+/, "", path)
    line = place; sub(/^.*:L?/, "", line)
    text = $0; sub(/^- [^ ]+ +[^ ]+ */, "", text); sub(/^:[[:space:]]*/, "", text)
    label = ""
    if (text ~ /^\([^)]*\)/) {
      label = substr(text, 2, index(text, ")") - 2)
      text = substr(text, index(text, ")") + 1); sub(/^:?[[:space:]]*/, "", text)
    }
    printf "finding\t%s\t%s\t%s\t%s\t%s\t%s\n", FILENAME, severity, path, line, label, text
  }'

# list_round_reports <round-dir>: the report files the round holds, the skeptic's first.
list_round_reports() {
  local report
  for report in "$1/skeptic.txt" "$1/verdicts/bugs-1.txt" "$1/verdicts/bugs-2.txt" "$1/verdicts/rules.txt"; do
    [ ! -f "$report" ] || printf '%s\n' "$report"
  done
}

# list_findings <report file>...: one `file<TAB>severity<TAB>path<TAB>line<TAB>topic<TAB>text` per finding under
# FINDINGS:. An empty topic keeps its tab, so split the row with awk -F '\t', never with read.
list_findings() {
  [ "$#" -gt 0 ] || return 0
  awk "$FINDINGS_AWK" "$@" | awk '/^finding\t/ { print substr($0, 9) }'
}

# list_merged_findings <report file>...: list_findings' rows, plus a seventh field "both" on a line both bug
# reviewers cite. Their two texts may be two problems, so the one row holds both.
list_merged_findings() {
  list_findings "$@" | awk -F '\t' -v OFS='\t' '
    function rank(severity) { return severity == "🔴" ? 3 : severity == "🟠" ? 2 : 1 }
    {
      key = $3 ":" $4
      if ($1 ~ /(^|\/)bugs-2\.txt$/ && (key in from_first)) {
        n = from_first[key]
        text[n] = text[n] " Also: " $6; both[n] = "both"
        if (rank($2) > rank(severity[n])) severity[n] = $2
        next
      }
      count++
      if ($1 ~ /(^|\/)bugs-1\.txt$/) from_first[key] = count
      file[count] = $1; severity[count] = $2; path[count] = $3; line[count] = $4; topic[count] = $5; text[count] = $6
    }
    END { for (n = 1; n <= count; n++) print file[n], severity[n], path[n], line[n], topic[n], text[n], both[n] }'
}

# list_bad_findings <report file>...: one `file<TAB>line` per bullet under FINDINGS: that is no finding.
list_bad_findings() {
  [ "$#" -gt 0 ] || return 0
  awk "$FINDINGS_AWK" "$@" | awk -F '\t' '$1 == "bad" { print $2 "\t" $3 }'
}

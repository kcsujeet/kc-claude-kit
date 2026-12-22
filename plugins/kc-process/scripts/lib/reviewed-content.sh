# shellcheck shell=bash
# shellcheck disable=SC2034 # read by the scripts that source this file
# Which content was reviewed, read from a pass folder's closed rounds and from the branch's last record.
# A content is written "<tree> <base ref> <head>", "-" for an unknown part. Sourced, never executed.

records_dir=${KC_SELF_CORRECT_DIR:-$HOME/.claude/self-correct}

# The value of a "name=value" line of a record or a round's meta.env, quotes removed.
get_field() { sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n 1 | tr -d "'"; }
get_repo_id() { (cd "$(git rev-parse --git-common-dir)" 2>/dev/null && pwd -P); }

# The pass folder's round-<k> folders, in order of k.
list_round_dirs() {
  local number
  for number in $(for dir in "$1"/round-*; do [ ! -d "$dir" ] || echo "${dir##*/round-}"; done | sort -n); do echo "$1/round-$number"; done
}

is_closed_round() { grep -qs '^SOURCE: check-review-round.sh' "$1/verdicts/verification.txt"; }

get_round_content() {
  local meta=$1/meta.env tree base head
  tree=$(get_field "$meta" TREE)
  head=$(get_field "$meta" HEAD_SHA)
  [ -n "$tree" ] || tree=$(git rev-parse --verify --quiet "$head^{tree}" || true)
  base=$(get_field "$meta" BASE)
  echo "${tree:--} ${base:--} ${head:--}"
}

# Prints the findings of every closed round of pass folder $1, "<path>:<line> (<topic>) <text>" each. A line both
# bug reviewers cite is one finding. Needs list_merged_findings (kc-reviewer's lib/findings.sh).
list_pass_findings() {
  local round report reports
  while IFS= read -r round; do
    if [ -z "$round" ] || ! is_closed_round "$round"; then continue; fi
    reports=()
    while IFS= read -r report; do reports+=("$report"); done < <(list_round_reports "$round")
    list_merged_findings ${reports[@]+"${reports[@]}"} | awk -F '\t' '{ print $3 ":" $4 ($5 == "" ? "" : " (" $5 ")") " " $6 }'
  done < <(list_round_dirs "$1")
}

# Prints the findings (the lines of <items file>) that no line of <outcomes file> names.
# An outcome names each item whose text holds, or is held by, its own, and the item at its path:line when there is
# just one: with two there, one could hide the other.
list_unnamed_items() {
  awk -F '\t' '
    function get_location(text,   found) {
      if (!match(text, /[A-Za-z0-9_.\/-]+\.[A-Za-z0-9]+:[0-9]+/)) return ""
      found = substr(text, RSTART, RLENGTH); sub(/^(\.\/)+/, "", found)
      return found
    }
    # Two locations are one when equal or when one is the other with leading folders, so a short
    # file name and a full path settle the same finding (b.txt:1 and src/shop/b.txt:1).
    function is_same_location(a, b) {
      if (a == "" || b == "") return 0
      if (a == b) return 1
      if (length(a) > length(b)) return substr(a, length(a) - length(b)) == "/" b
      return substr(b, length(b) - length(a)) == "/" a
    }
    # A quote of a finding may leave its (topic) out.
    function drop_topic(text) {
      if (match(text, /:[0-9]+ \([a-z0-9_ -]+\):?/)) return substr(text, 1, RSTART) substr(text, RSTART + 1, index(substr(text, RSTART), " ") - 2) substr(text, RSTART + RLENGTH)
      return text
    }
    FILENAME == ARGV[1] { items[++item_count] = drop_topic(tolower($0)); item_texts[item_count] = $0; next }
    {
      named_text = tolower($2); if (match(named_text, /:l[0-9]/)) named_text = substr(named_text, 1, RSTART) substr(named_text, RSTART + 2)
      named_text = drop_topic(named_text); named_location = get_location(named_text)
      located_count = 0
      for (i = 1; i <= item_count; i++) {
        is_text_match = index(items[i], named_text) > 0 || index(named_text, items[i]) > 0
        if (is_text_match && named_text != named_location) named[i] = 1
        if (is_same_location(named_location, get_location(items[i]))) { located_count++; located_item = i }
      }
      if (located_count == 1) named[located_item] = 1
    }
    END { for (i = 1; i <= item_count; i++) if (!(i in named)) print item_texts[i] }' "$1" "$2"
}

# The files the fixed and mechanical lines of fixes.txt lines on stdin name, one per line.
list_named_files() {
  awk -F '\t' '$1 == "fixed" { print $3; print $4 } $1 == "mechanical" { print $3 }' | tr ',' '\n' | sed 's/^ *//; s/ *$//' | { grep . || true; }
}

# list_fix_only_files <pass dir>: the files that are edited only to fix a reported finding: every fixed or
# mechanical line naming one settles a finding of a closed round. Lines the last closed round was opened with
# (its fixes-reviewed.txt) were covered by it, so they no longer count.
list_fix_only_files() {
  local round seen="" line work fix_only="" other="" files
  [ -f "$1/fixes.txt" ] || return 0
  while IFS= read -r round; do
    [ -z "$round" ] || [ ! -f "$round/fixes-reviewed.txt" ] || ! is_closed_round "$round" || seen=$round/fixes-reviewed.txt
  done < <(list_round_dirs "$1")
  work=$(mktemp -d)
  list_pass_findings "$1" > "$work/findings"
  while IFS= read -r line; do
    files=$(list_named_files <<< "$line")
    [ -n "$files" ] || continue
    printf '%s\n' "$line" > "$work/line"
    if [ -n "$(cut -f2 "$work/line")" ] \
      && [ "$(list_unnamed_items "$work/findings" "$work/line" | grep -c '' || true)" -lt "$(grep -c '' < "$work/findings" || true)" ]; then
      fix_only+="$files"$'\n'
    else
      other+="$files"$'\n'
    fi
  done < <(awk 'ARGC > 2 && FILENAME == ARGV[1] { seen[$0]++; next } seen[$0]-- > 0 { next } 1' ${seen:+"$seen"} "$1/fixes.txt")
  rm -rf "$work"
  { grep . <<< "$fix_only" || true; } | { grep -vxF -f <(printf '%s' "$other") || true; }
}

# Prints the kinds of risk pass-size.sh reports for <diff> and <changed-files>, one per line, without the path
# it names; "pass-size.sh failed" when it cannot run, so the person is asked rather than the check skipped.
list_risk_kinds() {
  local report
  # shellcheck disable=SC2154 # the scripts that source this file set reviewer_scripts
  report=$(bash "$reviewer_scripts/pass-size.sh" "$1" "$2" "$(git rev-parse --show-toplevel)" 2>/dev/null) || report="risk: pass-size.sh failed"
  printf '%s\n' "$report" | sed -n 's/^risk: //p' | { grep -vx none || true; } | sed -E 's/ \(.*\)$//' | sort -u
}

# The newest record of this repository's current branch, or nothing. Only a record written since the branch was
# created counts, so an earlier branch of the same name carries nothing; the default branch, or a branch whose
# creation time is unknown, has none. Needs get_branch_created_time (lib/hook-input.sh).
find_branch_record() {
  local branch created name records=()
  branch=$(git symbolic-ref --short -q HEAD) || return 0
  created=$(get_branch_created_time .)
  [ -n "$created" ] || return 0
  while IFS= read -r name; do [ -z "$name" ] || records+=("$records_dir/$name"); done < <(ls -t "$records_dir" 2>/dev/null)
  [ "${#records[@]}" -gt 0 ] || return 0
  KC_REPO="repo=$(get_repo_id)" KC_BRANCH="branch=$branch" awk -v created="$created" '
    function take() { if (is_repo && is_branch && written + 0 >= created + 0) { print file; found = 1; exit } }
    FNR == 1 { if (file != "") take(); file = FILENAME; is_repo = is_branch = written = 0 }
    $0 == ENVIRON["KC_REPO"] { is_repo = 1 }
    $0 == ENVIRON["KC_BRANCH"] { is_branch = 1 }
    /^written=/ { written = substr($0, 9) }
    END { if (!found) take() }' "${records[@]}"
}

# set_reviewed_content <pass dir or "">: sets reviewed_first, reviewed_full (the last full review), reviewed_last
# (the last review of any kind) and named_since (the content a later edit is measured from, to name it in
# fixes.txt). The pass folder's closed rounds win; without them the branch's last record says, and is named in
# carried_record, its unsettled findings still to settle.
set_reviewed_content() {
  local record round content pass_first=""
  reviewed_first="" reviewed_full="" reviewed_last="" named_since="" carried_record=""
  record=$(find_branch_record)
  if [ -n "$record" ]; then
    carried_record=$record
    reviewed_full=$(get_field "$record" full)
    reviewed_last=$(get_field "$record" reviewed)
    reviewed_first=$reviewed_full
    named_since="$(get_field "$record" tree) $(get_field "$record" base) $(get_field "$record" head)"
  fi
  [ -n "$1" ] || return 0
  while IFS= read -r round; do
    if [ -z "$round" ] || ! is_closed_round "$round"; then continue; fi
    content=$(get_round_content "$round")
    [ -n "$pass_first" ] || pass_first=$content
    reviewed_last=$content
    named_since=$content
    ! grep -qx 'ROUND: full' "$round/verdicts/verification.txt" || reviewed_full=$content
  done < <(list_round_dirs "$1")
  [ -z "$pass_first" ] || { reviewed_first=$pass_first; carried_record=""; }
}

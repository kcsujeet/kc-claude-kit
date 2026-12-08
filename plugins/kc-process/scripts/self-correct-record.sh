#!/usr/bin/env bash
# The record kc-process:self-correct leaves: which content it reviewed and fixed until clean, keyed on the
# content's git tree hash (tree-hash.sh), never a commit, so uncommitted work can be reviewed and a
# later commit of the same content matches it. kc-process:ready-for-human-review and the hand-off guard
# read it. One file per tree under ${KC_SELF_CORRECT_DIR:-$HOME/.claude/self-correct}.
#
#   self-correct-record.sh write --rounds <1-3> --open <n> --pass <dir> [--size small|full] [--tree <hash>] [--rounds-limited "<the person's words>"]
#       Records that the pass folder's rounds reviewed the content (default: the working tree as it
#       is now). Refused unless every round has verdict blocks, rounds after the first have fixes.txt,
#       and the last round's meta.env TREE (when it has one) is this content: content that changed
#       after the last round needs another round on the delta, except after round 3 (the last
#       review round): with final.txt present, every file changed since round 3's TREE must be the
#       third field of a final.txt `fixed` line (fixed<TAB>finding<TAB>file, one line per file); the
#       record then says settled_from=<round 3's TREE>. No further review round runs. The record says clean=yes only when
#       nothing is open and the last round found nothing (or final.txt settles what round 3 found).
#       Also refused without <pass>/kaizen.txt: the line `grepped unit surface growth: N hits` and, for every
#       unit touched-units.sh lists for round-1/review.diff, a line `<path><TAB>tidied: <what>` or
#       `<path><TAB>fine: <why, three or more words>` (kc-engineer:kaizen §KZ8).
#       A fresh judge: every round after the first is refused unless each of its verdict files carries a
#       line `REVIEWER: <dispatch id>`, fixes.txt carries a line `writer<TAB><round><TAB><id>` for that
#       round (the agent that wrote the fixes the round reviews), and no REVIEWER id of the round is that
#       writer's: an author does not grade its own fixes.
#       --rounds-limited "<the person's words>": the person said to stop reviewing before the round limit.
#       The words are recorded (rounds_limited=); content changed after the last round is then settled as
#       after round 3 (final.txt names every file changed since), with no further review round.
#       The record also says review_mode=parallel|sequential, the last round's meta.env REVIEW_MODE
#       (parallel when it has none; any other value is refused): both modes leave the same blocks.
#   self-correct-record.sh check <tree> [--clean]
#       Prints the record and exits 0 when one exists for that tree (with --clean, a clean one);
#       exits 1 otherwise.
#   self-correct-record.sh help
set -euo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer || echo /nonexistent)/scripts
touched_units=$(kit_plugin_root kc-engineer || echo /nonexistent)/skills/kaizen/scripts/touched-units.sh
records_dir=${KC_SELF_CORRECT_DIR:-$HOME/.claude/self-correct}
readonly MAX_ROUNDS=3

usage() {
  awk '/^#   self-correct-record.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0" >&2
  exit 2
}

is_tree_hash() { printf '%s' "$1" | grep -Eqx '[0-9a-f]{40}'; }

# Prints the number of findings a round's topic blocks list (bullets under FINDINGS:), file by file,
# so a SCOPE: block's boxes in the next file are never read as findings of the block before it.
list_round_findings() {
  awk 'FNR == 1 { in_findings = 0 } /^FINDINGS:/ { in_findings = 1; next } /^(TOPIC|SCOPE):/ { in_findings = 0 } in_findings && /^- / && !/^- (none|None)/ { print substr($0, 3) }' "$1"/verdicts/*
}
count_round_findings() { list_round_findings "$1" | wc -l | tr -d ' '; }
# Prints how many of the last round's findings and broken uses (the lines of <items file>) a final.txt fixed line
# names: its text holds, or is held by, the item's text, or both cite the same path:line.
count_settled_items() {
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
    FNR == NR { items[++item_count] = tolower($0); next }
    $1 == "fixed" && $2 != "" {
      fixed = tolower($2); fixed_location = get_location(fixed)
      for (i = 1; i <= item_count; i++) {
        is_text_match = index(items[i], fixed) > 0 || index(fixed, items[i]) > 0
        if (is_text_match || is_same_location(fixed_location, get_location(items[i]))) settled[i] = 1
      }
    }
    END { print length(settled) + 0 }' "$1" "$2" 2>/dev/null || echo 0
}

# Adds to problems a line for each part of <pass>/kaizen.txt that is missing (kc-engineer:kaizen §KZ8).
check_kaizen() {
  local pass_dir=$1 kaizen_file=$1/kaizen.txt unit missing=""
  if [ ! -f "$kaizen_file" ]; then
    problems+=("no kaizen.txt: run kc-engineer:kaizen and write <pass>/kaizen.txt, a line per unit touched-units.sh lists (<path><TAB>tidied: <what> or <path><TAB>fine: <why, three or more words>) and the line 'grepped unit surface growth: N hits'")
    return 0
  fi
  grep -Eqx 'grepped unit surface growth: [0-9]+ hits' "$kaizen_file" || problems+=("kaizen.txt has no receipt line 'grepped unit surface growth: N hits' (run unit-surface-growth.sh from kc-engineer:kaizen)")
  [ -f "$pass_dir/round-1/review.diff" ] || return 0
  if [ ! -f "$touched_units" ]; then
    problems+=("kc-engineer is not installed, so touched-units.sh cannot list the units that need a kaizen.txt verdict")
    return 0
  fi
  while IFS= read -r unit; do
    [ -n "$unit" ] || continue
    awk -F '\t' -v unit="$unit" '$1 == unit && ($2 ~ /^tidied: ./ || $2 ~ /^fine: [^ ]+ [^ ]+ [^ ]+/) { found = 1 } END { exit !found }' "$kaizen_file" || missing="$missing $unit"
  done < <(bash "$touched_units" "$pass_dir/round-1/review.diff" . 2>/dev/null || true)
  if [ -n "$missing" ]; then
    problems+=("kaizen.txt has no verdict for:$missing (add <path><TAB>tidied: <what> or <path><TAB>fine: <why, three or more words> for each unit touched-units.sh lists)")
  fi
}

# Adds to problems a line for each part of round $2's fresh-judge stamps that is missing or shows the round's
# fixes graded by the agent that wrote them: the REVIEWER: line of every verdict file, the writer line of
# fixes.txt for the round.
check_fresh_judge() {
  local pass_dir=$1 round=$2 writer verdict_file reviewer
  writer=$(awk -F '\t' -v round="$round" '$1 == "writer" && $2 == round { print $3; exit }' "$pass_dir/fixes.txt" 2>/dev/null || true)
  if [ -z "$writer" ]; then
    problems+=("round-$round: fixes.txt has no line 'writer<TAB>$round<TAB><id>' naming the agent that wrote the fixes this round reviews: a round graded by the agent that wrote the fixes is not a fresh judge")
    return 0
  fi
  for verdict_file in "$pass_dir/round-$round"/verdicts/*; do
    [ -f "$verdict_file" ] || continue
    # The session writes these three itself (its scope block, checklist and the verifier's output);
    # every other file is a reviewer's topic block.
    case $(basename "$verdict_file") in scope.txt | checklist.txt | verification.txt) continue ;; esac
    reviewer=$(sed -n 's/^REVIEWER:[[:space:]]*//p' "$verdict_file" | head -n 1 | tr -d '[:space:]')
    if [ -z "$reviewer" ]; then
      problems+=("round-$round: $(basename "$verdict_file") has no 'REVIEWER: <dispatch id>' line: stamp each verdict file with the id of the reviewer dispatch that wrote it")
    elif [ "$reviewer" = "$writer" ]; then
      problems+=("round-$round: $(basename "$verdict_file") was graded by $reviewer, the agent that wrote this round's fixes: dispatch a fresh reviewer for it")
    fi
  done
}

write_record() {
  local rounds="" open="" pass_dir="" size="" tree="" rounds_limited="" review_mode round dir problems=() findings broken clean=no meta_tree settled_from="" listed changed_file rounds_exhausted settled_count
  while [ "$#" -gt 0 ]; do
    [ "$#" -ge 2 ] || usage
    case "$1" in
      --rounds) rounds=$2 ;;
      --open) open=$2 ;;
      --pass) pass_dir=$2 ;;
      --size) size=$2 ;;
      --tree) tree=$2 ;;
      --rounds-limited) rounds_limited=$(printf '%s' "$2" | tr '\t\n' '  ') ;;
      *) usage ;;
    esac
    shift 2
  done
  printf '%s' "$rounds" | grep -Eqx '[1-9]' || { echo "self-correct-record: --rounds is the count of rounds, 1 to $MAX_ROUNDS" >&2; exit 2; }
  [ "$rounds" -le "$MAX_ROUNDS" ] || { echo "self-correct-record: at most $MAX_ROUNDS rounds: past that the fixes keep making findings, so stop and ask the person whether the approach is wrong" >&2; exit 2; }
  printf '%s' "$open" | grep -Eqx '[0-9]+' || { echo "self-correct-record: --open is a count" >&2; exit 2; }
  case "$size" in '' | small | full) ;; *) echo "self-correct-record: --size is small or full" >&2; exit 2 ;; esac
  [ -d "$pass_dir" ] || { echo "self-correct-record: --pass <dir> is the pass folder" >&2; exit 2; }
  [ -n "$tree" ] || tree=$(bash "$reviewer_scripts/tree-hash.sh") || exit 1
  is_tree_hash "$tree" || { echo "self-correct-record: $tree is not a tree hash" >&2; exit 2; }

  # The last review round is the limit (MAX_ROUNDS) or the round the person said to stop at: after it, final.txt settles the findings.
  rounds_exhausted=false
  if [ "$rounds" -eq "$MAX_ROUNDS" ] || [ -n "$rounds_limited" ]; then rounds_exhausted=true; fi

  for ((round = 1; round <= rounds; round++)); do
    dir=$pass_dir/round-$round
    if [ -z "$(ls -A "$dir/verdicts" 2>/dev/null)" ]; then
      problems+=("round-$round: no verdict blocks in round-$round/verdicts/")
    fi
  done
  if { [ "$rounds" -gt 1 ] || [ "$open" -gt 0 ]; } && [ ! -f "$pass_dir/fixes.txt" ]; then
    problems+=("no fixes.txt: a line per finding (fixed, mechanical or open) is the record of what the rounds fixed")
  fi
  check_kaizen "$pass_dir"
  for ((round = 2; round <= rounds; round++)); do check_fresh_judge "$pass_dir" "$round"; done
  review_mode=$(sed -n 's/^REVIEW_MODE=//p' "$pass_dir/round-$rounds/meta.env" 2>/dev/null | head -n 1 || true)
  [ -n "$review_mode" ] || review_mode=parallel
  case "$review_mode" in
    parallel | sequential) ;;
    *) problems+=("round-$rounds/meta.env: REVIEW_MODE=$review_mode is neither parallel nor sequential (review-mode.sh prints the mode)") ;;
  esac
  meta_tree=$(sed -n 's/^TREE=//p' "$pass_dir/round-$rounds/meta.env" 2>/dev/null | head -n 1 || true)
  if [ -n "$meta_tree" ] && [ "$meta_tree" != "$tree" ]; then
    if $rounds_exhausted && [ -f "$pass_dir/final.txt" ]; then
      settled_from=$meta_tree
      listed=$(awk -F '\t' '$1 == "fixed" && $3 != "" { print $3 }' "$pass_dir/final.txt")
      while IFS= read -r changed_file; do
        [ -n "$changed_file" ] || continue
        printf '%s\n' "$listed" | grep -qxF -- "$changed_file" || problems+=("$changed_file changed after round $rounds but no final.txt fixed line names it (fixed<TAB>finding<TAB>$changed_file): round $rounds is the last review round, so every edit since must settle a finding listed there")
      done < <(git -c core.quotePath=false diff --name-only "$meta_tree" "$tree")
    else
    problems+=("the content changed after round $rounds reviewed it (its TREE is $meta_tree, the content is $tree): review the delta as another round, within the $MAX_ROUNDS-round limit; after round $MAX_ROUNDS, settle the findings in final.txt instead")
    fi
  fi
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "self-correct-record: refused; the pass folder does not show the rounds ran:" >&2
    printf '  %s\n' "${problems[@]}" >&2
    exit 1
  fi

  findings=$(count_round_findings "$pass_dir/round-$rounds")
  broken=$(awk -F '\t' '$2 == "breaks" { n++ } END { print n + 0 }' "$pass_dir/round-$rounds/uses-verdicts.txt" 2>/dev/null || echo 0)
  # With the rounds used up, final.txt must settle each finding left (one fixed line per finding or broken use).
  # A finding fixed across files has one line per file, so count the distinct findings (field 2), not the lines.
  # A fixed line settles a finding only when it names it (count_settled_items), so an unrelated line settles nothing.
  open_items_file=$(mktemp)
  { list_round_findings "$pass_dir/round-$rounds"; awk -F '\t' '$2 == "breaks" { gsub(/^[ \t]+/, "", $1); print $1 }' "$pass_dir/round-$rounds/uses-verdicts.txt" 2>/dev/null || true; } > "$open_items_file"
  settled_count=$(count_settled_items "$open_items_file" "$pass_dir/final.txt")
  rm -f "$open_items_file"
  has_no_open_finding=false
  [ "$open" -ne 0 ] || has_no_open_finding=true
  has_no_findings=false
  [ "$findings" -ne 0 ] || [ "$broken" -ne 0 ] || has_no_findings=true
  has_all_findings_settled=false
  ! $rounds_exhausted || [ "$settled_count" -lt $((findings + broken)) ] || has_all_findings_settled=true
  if $has_no_open_finding && { $has_no_findings || $has_all_findings_settled; }; then
    clean=yes
  fi
  mkdir -p "$records_dir"
  {
    printf 'tree=%s\ndate=%s\nrounds=%s\nopen=%s\nclean=%s\npass=%s\n' "$tree" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$rounds" "$open" "$clean" "$pass_dir"
    printf 'review_mode=%s\n' "$review_mode"
    [ -z "$size" ] || printf 'size=%s\n' "$size"
    [ -z "$settled_from" ] || printf 'settled_from=%s\n' "$settled_from"
    [ -z "$rounds_limited" ] || printf 'rounds_limited=%s\n' "$rounds_limited"
  } > "$records_dir/$tree"
  echo "self-correct record written: $records_dir/$tree (clean=$clean)"
}

check_record() {
  local tree=$1 clean_only=false
  shift
  case "${1:-}" in
    '') ;;
    --clean) clean_only=true ;;
    *) usage ;;
  esac
  is_tree_hash "$tree" || usage
  [ -f "$records_dir/$tree" ] || return 1
  if $clean_only && ! grep -qx 'clean=yes' "$records_dir/$tree"; then
    return 1
  fi
  cat "$records_dir/$tree"
}

case "${1:-}" in
  help | --help | -h) { awk '/^#   self-correct-record.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0"; exit 0; } ;;
  write) shift; write_record "$@" ;;
  check) [ "$#" -ge 2 ] || usage; shift; check_record "$@" ;;
  *) usage ;;
esac

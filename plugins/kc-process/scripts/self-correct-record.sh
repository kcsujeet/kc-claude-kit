#!/usr/bin/env bash
# The record kc-process:self-correct leaves: which content it reviewed and fixed until clean, keyed on the
# content's git tree hash (tree-hash.sh), never a commit, so uncommitted work can be reviewed and a
# later commit of the same content matches it. kc-process:ready-for-human-review and the hand-off guard
# read it. One file per tree under ${KC_SELF_CORRECT_DIR:-$HOME/.claude/self-correct}.
#
#   self-correct-record.sh write --open <n> --pass <dir> [--size small|full] [--tree <hash>]
#       Records the content (default: the working tree as it is now). Refused unless every round-<k> of the pass
#       folder is closed (check-review-round.sh), no review is due for the content (next-review.sh), and every file
#       the change edited since its last review is named in a fixed or mechanical line of fixes.txt.
#       The review closes (clean=yes, exit 0) only when every finding is settled. An `open` line is not settled, nor
#       is a finding no line names: the record is then written with clean=no and an `unsettled=<finding>` line
#       each, they are printed, and it exits 1.
#       On a close it prints what was dismissed or moved, to name when the merge is asked for.
#       fixes.txt, one tab-separated line per finding, review or QA, and per edit made after the review. <finding>
#       starts with the number `findings` prints, or several (`1.7,1.8 what was done`), or with `new` for an edit no
#       finding asked for (a comment, a QA row, feedback); an unknown number is refused.
#         fixed<TAB><finding><TAB><test file changed since the first reviewed content>[<TAB><file>,<file>]
#         mechanical<TAB><finding>[<TAB><file>,<file>]  a rename, deletion, move or comment
#         dismissed<TAB><finding><TAB><reason>         dropped, not fixed: the reason cites a rule or
#                                                      convention (a box id, or an R<n> of .claude/review-conventions.md),
#                                                      or is `fails safe: <why>`, `pre-existing: <the check on the base>`
#                                                      or `not so: <what was read that shows the finding is wrong>`;
#                                                      never the plan or the scope (§SH<n>, §G2, "outside the approved
#                                                      paths"): they say what was agreed, not whether the code is right
#         moved<TAB><finding><TAB><where>              its own work: a ticket key, a pull request number or a link
#         asked<TAB><finding><TAB><the person's words> the person decided it
#         open<TAB><finding><TAB>checked: <what was read>; pick: <the recommended answer>
#                                                      waits for the person: only what the code, the ticket and the
#                                                      history cannot settle (they number --open)
#       A non-test file edited outside round 1's changed-files.txt, or a kind of risk (pass-size.sh) round 1's
#       diff did not have, is recorded as a widened= line and printed on the close, to name when asking for the merge.
#   self-correct-record.sh check <tree> [--clean]
#       Prints the record and exits 0 when one exists for that tree (with --clean, a clean one);
#       exits 1 otherwise. Content that differs from a recorded tree only by a release bump (the version line of a
#       plugin.json, marketplace.json or package.json, and CHANGELOG.md) keeps that record: nothing reviewed changed.
#   self-correct-record.sh findings --pass <dir>
#       Prints each finding of the closed rounds, "<round>.<n><TAB><path>:<line> (<topic>) <text>"; with no closed
#       round, the unsettled findings the branch's record carries.
#   self-correct-record.sh help
set -euo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"
# shellcheck source=lib/reviewed-content.sh
. "$scripts_dir/lib/reviewed-content.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer || echo /nonexistent)/scripts
# shellcheck source=/dev/null
. "$reviewer_scripts/lib/findings.sh"

usage() {
  awk '/^#   self-correct-record.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0" >&2
  exit 2
}

is_tree_hash() { grep -Eqx '[0-9a-f]{40}' <<< "$1"; }

# Paths of test files: the same rule select-topics.sh and pass-size.sh read (KC_RISK_TEST_PATHS).
# shellcheck source=/dev/null
. "$reviewer_scripts/lib/risk-paths.sh"
# A dismissal's reason cites a rule: a box id, or a rule of the repo's .claude/review-conventions.md.
readonly RULE_CITATION='(§[A-Z]{1,3}[0-9]+|(^|[^A-Za-z0-9])R[0-9]+([^0-9]|$)|review-conventions\.md)'

# Work a finding can be moved to: a ticket key, a pull request or issue number, or a link.
readonly MOVED_TO='([A-Z][A-Z0-9]+-[0-9]+|#[0-9]+|https?://[^ ]+)'
# A dismissed finding that is wrong, that the change did not cause, or whose worst outcome is a refusal, says so and
# why (3 words or more).
readonly DISMISSAL_REASON='^(fails safe|pre-existing|not so): *[^ ]+( +[^ ]+){2,}'
# The plan and the scope say what was agreed to build, so neither shows that a finding is wrong.
readonly PLAN_CITATION='§(SH[0-9]+|G2)([^0-9]|$)'
# A path or a scope in the code is no plan reason: the phrase must name the plan, the ticket or the agreed work, or be
# "out of scope" on its own (ending the reason, or followed by "for" or "of").
readonly PLAN_REASON='(((outside|beyond|out of|not (in|within|part of)) (of )?(the|this|that|its|our) ((approved|agreed|planned) )?(plan|scope|shape|ticket|task|issue|pull request|pr)|(outside|beyond|out of|not (in|within|part of)) (of )?((the|this|that|its|our) )?(approved|agreed|planned) (paths?|plan|scope|shape)|(the |our )?(approved|agreed) (plan|shape|scope|paths?))([^a-z]|$)|(outside|beyond|out of|not (in|within)) scope( for | of |[,.;:]|$))'
# What a question to the person rests on: what was read first, and the answer recommended.
readonly OPEN_REASON='^checked: *[^ ].*; *pick: *[^ ]'

# Succeeds when a dismissal's reason rests on the plan or the scope: a plan rule is the only rule it cites, or it says
# so (a fails safe, pre-existing or not so reason, which says what was read, only when that is how it starts).
rests_on_plan() {
  local reason reason_without_plan_rules
  reason=$(tr '[:upper:]' '[:lower:]' <<< "$1")
  if grep -Eq "$PLAN_CITATION" <<< "$1"; then
    reason_without_plan_rules=$(sed -E "s/$PLAN_CITATION/ /g" <<< "$1")
    grep -Eq "$RULE_CITATION" <<< "$reason_without_plan_rules" || return 0
  fi
  if grep -Eq "$DISMISSAL_REASON" <<< "$reason"; then
    grep -Eq "^[a-z -]+: *((it|this|that) is |it's )?$PLAN_REASON" <<< "$reason"
    return
  fi
  grep -Eq "$PLAN_REASON" <<< "$reason"
}

# Adds to problems a line when the settlement on line <n> of <file name> does not say what it must.
check_settlement() {
  local place="$1 line $2" status=$3 detail=$4
  case "$status" in
    dismissed)
      if rests_on_plan "$detail"; then
        problems+=("$place: the plan or the scope is no reason to drop a finding: it says what was agreed, not whether the code is right. Fix it, move it to a named ticket or pull request, or ask the person and quote their words; got '$detail'")
        return 0
      fi
      grep -Eq "$RULE_CITATION|$DISMISSAL_REASON" <<< "$detail" \
        || problems+=("$place: a dismissal's reason cites the rule or convention it rests on (a box id, or an R<n> of .claude/review-conventions.md), or is 'fails safe: <why>', 'pre-existing: <the check on the base>' or 'not so: <what you read>'; got '$detail'") ;;
    moved)
      grep -Eq "$MOVED_TO" <<< "$detail" \
        || problems+=("$place: a moved finding names the work that has it (a ticket key, a pull request number or a link); got '$detail'") ;;
    asked)
      grep -q '[^[:space:]]' <<< "$detail" || problems+=("$place: an asked finding quotes the person's words") ;;
  esac
}

# Prints pass folder $1's numbered findings: the closed rounds', else the ones the branch's record carries (needs
# set_reviewed_content).
list_findings_to_settle() {
  list_pass_findings "$1"
  [ -z "$carried_record" ] || list_carried_findings "$carried_record"
}

# Prints "<number> <finding>" for each number fixes.txt field $2 starts with, from the findings in file $1; the
# field itself when it starts with none (new).
describe_findings() {
  awk -F '\t' -v field="$2" '
    BEGIN { split(field, words, " "); count = split(words[1], numbers, ","); for (i = 1; i <= count; i++) wanted[numbers[i]] = 1 }
    $1 in wanted { print $1 " " $2; found = 1 }
    END { if (!found) print field }' "$1"
}

# Reads <pass>/fixes.txt, the record of what became of each finding. Adds each open finding to unsettled, a line to
# problems for each malformed line, and each file a line names to named. $2 is --open, $3 the content recorded, $4
# the first reviewed content: a fixed line's test changed since then. $5 is the file of numbered findings.
check_fixes_record() {
  local record=$1/fixes.txt open=$2 tree=$3 first_tree=$4 findings_file=$5 fix_files="" can_diff=false line_number=0 open_lines=0 status finding detail files numbers number item
  [ -f "$record" ] || return 0
  if fix_files=$(git -c core.quotePath=false diff --name-only "$first_tree" "$tree" 2>/dev/null); then can_diff=true; fi
  while IFS=$'\t' read -r status finding detail files || [ -n "$status" ]; do
    line_number=$((line_number + 1))
    [ -n "$status" ] || continue
    if [ -z "$finding" ]; then
      problems+=("fixes.txt line $line_number: no finding after '$status'")
      continue
    fi
    numbers=${finding%% *}
    if [[ $numbers =~ ^[0-9]+\.[0-9]+(,[0-9]+\.[0-9]+)*$ ]]; then
      for number in ${numbers//,/ }; do
        cut -f1 "$findings_file" | grep -qxF -- "$number" \
          || problems+=("fixes.txt line $line_number: no finding is numbered $number (self-correct-record.sh findings --pass <dir> lists them)")
      done
    elif [ "$numbers" != new ]; then
      problems+=("fixes.txt line $line_number: the second field starts with the finding's number (1.2, or 1.2,1.3), or new for an edit no finding asked for; got '$finding'")
    fi
    case "$status" in
      fixed)
        named+=("$detail" "$files")
        if [ -z "$detail" ]; then
          problems+=("fixes.txt line $line_number: a fix names the test that fails when it is broken")
        elif ! grep -Eq "$KC_RISK_TEST_PATHS" <<< "$detail"; then
          problems+=("fixes.txt line $line_number: $detail is not a test file")
        elif $can_diff && ! grep -qxF -- "$detail" <<< "$fix_files"; then
          problems+=("fixes.txt line $line_number: the edits since the review don't add or change $detail")
        fi ;;
      mechanical) named+=("$detail") ;;
      dismissed | moved | asked) check_settlement fixes.txt "$line_number" "$status" "$detail" ;;
      open)
        open_lines=$((open_lines + 1))
        while IFS= read -r item; do unsettled+=("$item ($detail)"); done < <(describe_findings "$findings_file" "$finding")
        grep -Eq "$OPEN_REASON" <<< "$detail" \
          || problems+=("fixes.txt line $line_number: an open finding waits for the person, so it says 'checked: <what you read>; pick: <your answer>'. One you can settle is fixed, dismissed or moved instead; got '$detail'") ;;
      *) problems+=("fixes.txt line $line_number: '$status' is not fixed, mechanical, dismissed, moved, asked or open") ;;
    esac
  done < "$record"
  [ "$open_lines" = "$open" ] || problems+=("fixes.txt has $open_lines open line(s), --open says $open")
}

# Prints what the edits (round 1's content to $2) add to round 1's footprint: files the branch edited
# outside round 1's changed files that are not tests (a fix brings its test), and kinds of risk
# (pass-size.sh) round 1's diff did not have. A fix inside an auth or payments change asks nothing new.
get_widened_footprint() {
  local round_one=$1/round-1 tree=$2 round_one_tree round_one_base round_one_head outside_files fix_diff fix_files round_one_risks fix_risks new_risks
  is_closed_round "$round_one" && [ -f "$round_one/changed-files.txt" ] || return 0
  read -r round_one_tree round_one_base round_one_head <<< "$(get_round_content "$round_one")"
  [ "$round_one_tree" != "$tree" ] || return 0
  fix_files=$(mktemp)
  list_own_changed_files "$round_one_tree" "$tree" "$round_one_base" "$round_one_head" > "$fix_files"
  outside_files=$(grep -vxF -f "$round_one/changed-files.txt" "$fix_files" | grep -vE "$KC_RISK_TEST_PATHS" || true)
  fix_diff=$(mktemp)
  git diff --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$round_one_tree" "$tree" > "$fix_diff" 2>/dev/null || true
  round_one_risks=$(list_risk_kinds "$round_one/review.diff" "$round_one/changed-files.txt")
  fix_risks=$(list_risk_kinds "$fix_diff" "$fix_files")
  new_risks=$(comm -13 <(printf '%s\n' "$round_one_risks") <(printf '%s\n' "$fix_risks") | grep . || true)
  # A failed run on both sides would cancel out above; the person is asked instead.
  if grep -qx 'pass-size.sh failed' <<< "$fix_risks"; then new_risks="pass-size.sh failed"; fi
  rm -f "$fix_diff" "$fix_files"
  [ -z "$outside_files" ] || awk '{ print "outside round 1: " $0 }' <<< "$outside_files"
  [ -z "$new_risks" ] || awk '{ print "new risk: " $0 }' <<< "$new_risks"
}

# Prints what was dismissed or moved instead of fixed, so the person hears each reason when the merge is asked for.
list_unfixed_findings() {
  local unfixed="" status finding detail item
  if [ -f "$1/fixes.txt" ]; then
    unfixed=$(while IFS=$'\t' read -r status finding detail _ || [ -n "$status" ]; do
      [ "$status" = dismissed ] || [ "$status" = moved ] || continue
      while IFS= read -r item; do printf '  %s: %s (%s)\n' "$status" "$item" "$detail"; done < <(describe_findings "$2" "$finding")
    done < "$1/fixes.txt" | sort -u)
  fi
  [ -z "$unfixed" ] || printf 'Not fixed; name each when you ask for the merge:\n%s\n' "$unfixed"
}

write_record() {
  local open="" pass_dir="" size="" tree="" widened="" findings_file round due problems=() unsettled=() named=() item clean=no own_changed="" changed_file named_files line since_tree since_base since_head branch
  while [ "$#" -gt 0 ]; do
    [ "$#" -ge 2 ] || usage
    case "$1" in
      --open) open=$2 ;;
      --pass) pass_dir=$2 ;;
      --size) size=$2 ;;
      --tree) tree=$2 ;;
      *) usage ;;
    esac
    shift 2
  done
  grep -Eqx '[0-9]+' <<< "$open" || { echo "self-correct-record: --open is a count" >&2; exit 2; }
  case "$size" in '' | small | full) ;; *) echo "self-correct-record: --size is small or full" >&2; exit 2 ;; esac
  [ -d "$pass_dir" ] || { echo "self-correct-record: --pass <dir> is the pass folder" >&2; exit 2; }
  [ -n "$tree" ] || tree=$(bash "$reviewer_scripts/tree-hash.sh") || exit 1
  is_tree_hash "$tree" || { echo "self-correct-record: $tree is not a tree hash" >&2; exit 2; }

  while IFS= read -r round; do
    [ -z "$round" ] || is_closed_round "$round" || problems+=("$(basename "$round"): not closed: run check-review-round.sh on it")
  done < <(list_round_dirs "$pass_dir")
  due=$(bash "$scripts_dir/next-review.sh" --pass "$pass_dir" --tree "$tree")
  if ! grep -qx 'REVIEW=none' <<< "$due"; then
    problems+=("a review of this content is due: $(paste -sd ' ' - <<< "$due")")
  fi
  set_reviewed_content "$pass_dir"
  findings_file=$(mktemp)
  # Expanded now: the local is gone when the trap runs.
  # shellcheck disable=SC2064
  trap "rm -f $(printf '%q' "$findings_file")" EXIT
  list_findings_to_settle "$pass_dir" > "$findings_file"
  [ "$open" -eq 0 ] || [ -f "$pass_dir/fixes.txt" ] || problems+=("no fixes.txt: a line per finding (fixed, mechanical, dismissed, moved, asked or open) is the record of what became of it")
  check_fixes_record "$pass_dir" "$open" "$tree" "${reviewed_first%% *}" "$findings_file"
  if [ -n "$reviewed_last" ]; then
    read -r since_tree since_base since_head <<< "$named_since"
    own_changed=$(list_own_changed_files "$since_tree" "$tree" "$since_base" "$since_head")
    named_files=$(printf '%s\n' ${named[@]+"${named[@]}"} | tr ',' '\n' | sed 's/^ *//; s/ *$//')
    while IFS= read -r changed_file; do
      [ -z "$changed_file" ] || grep -qxF -- "$changed_file" <<< "$named_files" \
        || problems+=("$changed_file changed after the review but no fixed or mechanical line of fixes.txt names it")
    done <<< "$own_changed"
  fi
  widened=$(get_widened_footprint "$pass_dir" "$tree")
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "self-correct-record: refused:" >&2
    printf '  %s\n' "${problems[@]}" >&2
    exit 1
  fi

  # Every finding is named by a line that says what became of it, or it is unsettled.
  while IFS= read -r item; do
    [ -z "$item" ] || unsettled+=("$item")
  done < <(list_unnamed_items "$findings_file" <(cat "$pass_dir/fixes.txt" 2>/dev/null) | tr '\t' ' ')
  [ "${#unsettled[@]}" -gt 0 ] || clean=yes
  branch=$(git symbolic-ref --short -q HEAD || true)
  mkdir -p "$records_dir"
  {
    printf 'written=%s\n' "$(date +%s)"
    printf 'tree=%s\ndate=%s\nopen=%s\nclean=%s\npass=%s\n' "$tree" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$open" "$clean" "$pass_dir"
    [ -z "$size" ] || printf 'size=%s\n' "$size"
    printf 'base=%s\nhead=%s\n' "$(awk '{ print $2 }' <<< "$reviewed_last")" "$(git rev-parse HEAD)"
    printf 'reviewed=%s\nfull=%s\nrepo=%s\nbranch=%s\n' "$reviewed_last" "$reviewed_full" "$(get_repo_id)" "$branch"
    [ -z "$widened" ] || awk '{ print "widened=" $0 }' <<< "$widened"
    [ "$clean" = yes ] || printf 'unsettled=%s\n' "${unsettled[@]}"
  } > "$records_dir/$tree"
  echo "self-correct record written: $records_dir/$tree (clean=$clean)"
  if [ "$clean" = no ]; then
    echo "The review is not closed. Settle each of these: fix it, drop it with its reason (dismissed), or move it to a named ticket or pull request (moved). Ask the person only about one that the code, the ticket and the history cannot settle, with what you checked and your pick:" >&2
    printf '  %s\n' "${unsettled[@]}" >&2
    return 1
  fi
  list_unfixed_findings "$pass_dir" "$findings_file"
  [ -z "$widened" ] || printf 'Reached past the reviewed change; name these when you ask for the merge:\n%s\n' "$(awk '{ print "  " $0 }' <<< "$widened")"
}

# The files a release bump rewrites: a manifest whose version lines alone changed, and the changelog.
readonly MANIFEST_FILES='(^|/)(plugin|marketplace|package)\.json$'
readonly BUMP_SEARCH_LIMIT=200 # newest records looked at: a bump follows its review within the same task

# is_release_bump <tree a> <tree b>: succeeds when the trees differ only by a release bump.
is_release_bump() {
  local changed_path changed_lines
  while IFS= read -r changed_path; do
    case "$(basename "$changed_path")" in CHANGELOG.md) continue ;; esac
    grep -Eq "$MANIFEST_FILES" <<< "$changed_path" || return 1
    # Read whole before it is tested: a grep -q that ends a long pipe early fails the pipe under pipefail.
    changed_lines=$(git diff -U0 "$1" "$2" -- ":(top,literal)$changed_path" | sed '1,/^@@/d' | grep -E '^[-+]') || return 1
    ! grep -Evq "$VERSION_LINE" <<< "$changed_lines" || return 1
  done < <(git diff-tree -r --name-only --no-renames "$1" "$2")
}

# find_record <tree>: prints the record file of that content, or of the content it is a release bump of.
find_record() {
  local record_name
  if [ -f "$records_dir/$1" ]; then echo "$records_dir/$1"; return 0; fi
  git cat-file -e "$1^{tree}" 2>/dev/null || return 1
  while IFS= read -r record_name; do
    if is_release_bump "$record_name" "$1"; then echo "$records_dir/$record_name"; return 0; fi
  # Only the records of trees this repository holds, asked for in one call.
  done < <({ ls -t "$records_dir" 2>/dev/null || true; } | awk -v limit="$BUMP_SEARCH_LIMIT" 'NR <= limit' | git cat-file --batch-check='%(objectname) %(objecttype)' | sed -n 's/ tree$//p')
  return 1
}

print_findings() {
  [ "$#" -eq 2 ] && [ "$1" = --pass ] && [ -d "$2" ] || usage
  set_reviewed_content "$2"
  list_findings_to_settle "$2"
}

check_record() {
  local tree=$1 clean_only=false record_file
  shift
  case "${1:-}" in
    '') ;;
    --clean) clean_only=true ;;
    *) usage ;;
  esac
  is_tree_hash "$tree" || usage
  record_file=$(find_record "$tree") || return 1
  if $clean_only && ! grep -qx 'clean=yes' "$record_file"; then
    return 1
  fi
  cat "$record_file"
}

case "${1:-}" in
  help | --help | -h) { awk '/^#   self-correct-record.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0"; exit 0; } ;;
  write) shift; write_record "$@" ;;
  findings) shift; print_findings "$@" ;;
  check) [ "$#" -ge 2 ] || usage; shift; check_record "$@" ;;
  *) usage ;;
esac

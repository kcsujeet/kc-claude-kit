#!/usr/bin/env bash
# The record kc-process:self-correct leaves: which content it reviewed and fixed until clean, keyed on the
# content's git tree hash (tree-hash.sh), never a commit, so uncommitted work can be reviewed and a
# later commit of the same content matches it. kc-process:ready-for-human-review and the hand-off guard
# read it. One file per tree under ${KC_SELF_CORRECT_DIR:-$HOME/.claude/self-correct}.
#
#   self-correct-record.sh write --rounds <1-2> --open <n> --pass <dir> [--size small|full] [--tree <hash>] [--rounds-limited "<the person's words>"] [--scope-approved "<the person's words>"]
#       Records that the pass folder's rounds reviewed the content (default: the working tree as it
#       is now). This is the round close: every check of the pass folder runs here, once, and
#       ready-receipt.sh only asks whether a clean record names the pushed content. Refused unless every
#       round has verdict blocks and the verifier's passing output (verdicts/verification.txt), rounds after the first (or an open finding) have a well-formed fixes.txt
#       (below), and the last round's meta.env TREE (when it has one) is this content: content that changed
#       after the last round needs another round on the delta, except after the last round (round 2):
#       with final.txt present, every file changed since the last round's TREE must be the
#       third field of a final.txt `fixed` line (fixed<TAB>finding<TAB>file, one line per file); the
#       record then says settled_from=<the last round's TREE>. No further review round runs.
#       The review closes (clean=yes, exit 0) only when every finding is settled. An `open` line is not settled, nor
#       is a finding or broken use no line names: the record is then written with clean=no and an
#       `unsettled=<finding>` line each, they are printed, and it exits 1. What settles a finding: of an earlier
#       round, its fixes.txt line; of the last round, a final.txt line once no round is left, or with one round
#       a dismissed, moved or asked line of fixes.txt. A line settles the finding whose words it quotes; one that
#       gives only the path:line, or other words, settles the finding there when it is the only one.
#       On a close it prints what was dismissed or moved, to show the person with the diff.
#       fixes.txt, one tab-separated line per finding, each line one of:
#         fixed<TAB><finding><TAB><test file changed since round 1's content>
#         mechanical<TAB><finding>                     a rename, deletion, move or comment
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
#         writer<TAB><round><TAB><id>                  the agent that wrote the fixes that round reviews
#       Round 2 also needs uses.txt (trace-uses.sh on its diff) and uses-verdicts.txt, a line per listed use:
#       `<use line><TAB>fine|breaks|changes<TAB><why, three or more words>`, never one reason stamped on all.
#       A fresh judge: every round after the first is refused unless each of its verdict files carries a
#       line `REVIEWER: <dispatch id>`, fixes.txt carries a line `writer<TAB><round><TAB><id>` for that
#       round (the agent that wrote the fixes the round reviews), and no REVIEWER id of the round is that
#       writer's: an author does not grade its own fixes.
#       --rounds-limited "<the person's words>": the person said to stop reviewing before the round limit.
#       The words are recorded (rounds_limited=); content changed after the last round is then settled as
#       after the last round (final.txt names every file changed since), with no further review round.
#       --scope-approved "<the person's words>": the fixes since round 1 edit a non-test file outside round 1's
#       changed-files.txt, or add a kind of risk (pass-size.sh) round 1's diff did not have; a fix that widens
#       the change is the person's call, so the record is refused without their words, and records them.
#       A later push (the current branch is already on its remote: git ls-remote) has one round: with
#       --rounds 1 content changed after round 1 is settled in final.txt with no --rounds-limited words, when
#       round-1 has uses.txt and uses-verdicts.txt (round 2's rule) for the fixes; the record says on_remote=yes.
#       Only the branch's own edits count as changed since a round: a merge of the base into the branch
#       brings files the base changed, and those (or a file whose branch-side change is the same) are not edits.
#   self-correct-record.sh check <tree> [--clean]
#       Prints the record and exits 0 when one exists for that tree (with --clean, a clean one);
#       exits 1 otherwise. Content that differs from a recorded tree only by a release bump (the version line of a
#       plugin.json, marketplace.json or package.json, and CHANGELOG.md) keeps that record: nothing reviewed changed.
#   self-correct-record.sh reviewed-push <base>
#       Prints the tree of the newest commit of the current branch, already pushed and not in <base>, whose content has a
#       clean record: what gather-review.sh --since-tree takes on a later push, so nothing is reviewed twice. Prints
#       nothing when the branch was never pushed or none of it was reviewed: the whole change is then reviewed.
#   self-correct-record.sh help
set -euo pipefail

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
# shellcheck source=lib/git-changes.sh
. "$scripts_dir/lib/git-changes.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer || echo /nonexistent)/scripts
records_dir=${KC_SELF_CORRECT_DIR:-$HOME/.claude/self-correct}
readonly MAX_ROUNDS=2

usage() {
  awk '/^#   self-correct-record.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0" >&2
  exit 2
}

is_tree_hash() { grep -Eqx '[0-9a-f]{40}' <<< "$1"; }

# Prints the findings a round's topic blocks list (bullets under FINDINGS:), file by file,
# so a SCOPE: block's boxes in the next file are never read as findings of the block before it. A reviewer's count
# of the rewrites it checked is no finding.
list_round_findings() {
  awk 'FNR == 1 { in_findings = 0 } /^FINDINGS:/ { in_findings = 1; next } /^(TOPIC|SCOPE):/ { in_findings = 0 } in_findings && /^- / && !/^- (none|None|[0-9]+ rewrites? checked)/ { print substr($0, 3) }' "$1"/verdicts/*
}
# Prints a round's findings, then the uses its fixes broke.
list_round_items() {
  list_round_findings "$1"
  [ ! -f "$1/uses-verdicts.txt" ] || awk -F '\t' '$2 == "breaks" { gsub(/^[ \t]+/, "", $1); print $1 }' "$1/uses-verdicts.txt"
}

# Prints the findings and broken uses (the lines of <items file>) that no line of <outcomes file> names.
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
    FILENAME == ARGV[1] { items[++item_count] = tolower($0); item_texts[item_count] = $0; next }
    {
      named_text = tolower($2); named_location = get_location(named_text)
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

# Prints the lines that say what became of the last round's findings: final.txt's when no round is left ($3), with
# one round the fixes.txt lines that change no code, and any open line, which check_fixes_record already lists.
list_last_round_outcomes() {
  local pass_dir=$1 rounds=$2 rounds_exhausted=$3
  if $rounds_exhausted && [ -f "$pass_dir/final.txt" ]; then
    awk -F '\t' '$1 ~ /^(fixed|dismissed|moved|asked)$/' "$pass_dir/final.txt"
  fi
  if [ -f "$pass_dir/fixes.txt" ]; then
    awk -F '\t' -v rounds="$rounds" '
      { is_open = $1 == "open"; is_only_round = rounds == 1; is_settled_unfixed = $1 ~ /^(dismissed|moved|asked)$/ }
      is_open { print; next }
      is_only_round && is_settled_unfixed' "$pass_dir/fixes.txt"
  fi
}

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

# Checks the final.txt lines that settle a finding without a fix, as check_fixes_record does for fixes.txt.
check_final_record() {
  local record=$1/final.txt line_number=0 status finding detail
  [ -f "$record" ] || return 0
  while IFS=$'\t' read -r status finding detail || [ -n "$status" ]; do
    line_number=$((line_number + 1))
    check_settlement final.txt "$line_number" "$status" "$detail"
  done < "$record"
}

# Reads <pass>/fixes.txt, the record of what became of each finding. Adds each open finding to unsettled, and a
# line to problems for each malformed line. $2 is --open, $3 the content recorded. A fixed line names a test file changed since round 1's
# content (its meta.env TREE, else HEAD_SHA), when git has that content.
check_fixes_record() {
  local pass_dir=$1 open=$2 tree=$3 record=$1/fixes.txt round_one_ref fix_files="" can_diff=false line_number=0 open_lines=0 status finding detail
  [ -f "$record" ] || return 0
  round_one_ref=$(sed -n 's/^TREE=//p' "$pass_dir/round-1/meta.env" 2>/dev/null | head -n 1 || true)
  [ -n "$round_one_ref" ] || round_one_ref=$(sed -nE "s/^HEAD_SHA='?([0-9a-f]{40})'?$/\1/p" "$pass_dir/round-1/meta.env" 2>/dev/null | head -n 1 || true)
  if [ -n "$round_one_ref" ] && fix_files=$(git -c core.quotePath=false diff --name-only "$round_one_ref" "$tree" 2>/dev/null); then can_diff=true; fi
  while IFS=$'\t' read -r status finding detail || [ -n "$status" ]; do
    line_number=$((line_number + 1))
    [ -n "$status" ] || continue
    if [ -z "$finding" ]; then
      problems+=("fixes.txt line $line_number: no finding after '$status'")
      continue
    fi
    case "$status" in
      fixed)
        if [ -z "$detail" ]; then
          problems+=("fixes.txt line $line_number: a fix names the test that fails when it is broken")
        elif ! grep -Eq "$KC_RISK_TEST_PATHS" <<< "$detail"; then
          problems+=("fixes.txt line $line_number: $detail is not a test file")
        elif $can_diff && ! grep -qxF -- "$detail" <<< "$fix_files"; then
          problems+=("fixes.txt line $line_number: the fixes since round 1 don't add or change $detail")
        fi ;;
      mechanical | writer) ;;
      dismissed | moved | asked) check_settlement fixes.txt "$line_number" "$status" "$detail" ;;
      open)
        open_lines=$((open_lines + 1))
        unsettled+=("$finding ($detail)")
        grep -Eq "$OPEN_REASON" <<< "$detail" \
          || problems+=("fixes.txt line $line_number: an open finding waits for the person, so it says 'checked: <what you read>; pick: <your answer>'. One you can settle is fixed, dismissed or moved instead; got '$detail'") ;;
      *) problems+=("fixes.txt line $line_number: '$status' is not fixed, mechanical, dismissed, moved, asked, open or writer") ;;
    esac
  done < "$record"
  [ "$open_lines" = "$open" ] || problems+=("fixes.txt has $open_lines open line(s), --open says $open")
}

# A use verdict's reason is at least this many words: "fine" alone says the use was not read.
readonly MIN_USE_REASON_WORDS=3
# With this many verdicts or more, one reason shared by all of them was stamped, not written per use.
readonly MIN_VERDICTS_FOR_STAMPED_REASON=3

# Adds to problems a line for each gap in round $2's record of the uses of what its fixes changed: every use
# line of uses.txt (trace-uses.sh's, indented) has one `<use line><TAB>fine|breaks|changes<TAB><why, three or
# more words>` line in uses-verdicts.txt, and the reasons are not one stamped on all.
check_uses_record() {
  local dir=$1/round-$2 summary use_count missing bad has_one_stamped_reason
  if [ ! -f "$dir/uses.txt" ] || [ ! -f "$dir/uses-verdicts.txt" ]; then
    problems+=("round-$2: no uses.txt and uses-verdicts.txt (trace-uses.sh on the round's diff, and a verdict per use)")
    return 0
  fi
  summary=$({ grep -E '^  [^ ]' "$dir/uses.txt" || true; } | awk -F '\t' -v min_reason_words="$MIN_USE_REASON_WORDS" -v min_stamped_verdicts="$MIN_VERDICTS_FOR_STAMPED_REASON" '
    FILENAME == ARGV[1] {
      is_verdict = $2 == "fine" || $2 == "breaks" || $2 == "changes"
      if (is_verdict && split($3, reason_words, " ") >= min_reason_words) {
        judged[$1] = 1; verdicts++
        if (!($3 in seen_reason)) { seen_reason[$3] = 1; distinct_reasons++ }
      } else if (length($0) > 0) bad++
      next
    }
    { uses++; if (!($0 in judged)) missing++ }
    END { printf "%d\t%d\t%d\t%d\n", uses, missing, bad, (verdicts >= min_stamped_verdicts && distinct_reasons == 1) }' "$dir/uses-verdicts.txt" -)
  IFS=$'\t' read -r use_count missing bad has_one_stamped_reason <<< "$summary"
  [ "$missing" -eq 0 ] || problems+=("round-$2: $missing of $use_count listed use(s) have no line in uses-verdicts.txt (<the use line copied exactly><TAB>fine|breaks|changes<TAB><why, three or more words>)")
  [ "$bad" -eq 0 ] || problems+=("round-$2: $bad line(s) of uses-verdicts.txt are not <use line><TAB>fine|breaks|changes<TAB><reason, three or more words>")
  [ "$has_one_stamped_reason" = 0 ] || problems+=("round-$2: every line of uses-verdicts.txt gives the same reason: say what each use does with the change")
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

# Prints the files the branch itself edited between the content a round read ($1, its meta.env TREE) and the
# content now ($2): a file differing between them whose branch-side change (its +/- lines against the merge base
# of the base ref and the head, then and now) differs. A merge of the base into the branch changes the files the
# base changed, and those are not edits. $3 is the round's meta.env: without its BASE and HEAD_SHA (or a base
# or merge base git cannot find) every file that differs is listed.
list_own_changed_files() {
  local before_tree=$1 now_tree=$2 meta=$3 base_ref before_head old_base new_base changed_file
  base_ref=$(sed -n 's/^BASE=//p' "$meta" 2>/dev/null | head -n 1 | tr -d "'" || true)
  before_head=$(sed -nE "s/^HEAD_SHA='?([0-9a-f]{40})'?$/\1/p" "$meta" 2>/dev/null | head -n 1 || true)
  if [ -n "$base_ref" ] && [ -n "$before_head" ] \
    && old_base=$(git merge-base "$base_ref" "$before_head" 2>/dev/null) \
    && new_base=$(git merge-base "$base_ref" HEAD 2>/dev/null); then
    while IFS= read -r changed_file; do
      [ -n "$changed_file" ] || continue
      if [ "$(git diff --no-ext-diff -U0 "$old_base" "$before_tree" -- "$changed_file" | grep -E '^[+-]' | grep -vE '^(\+\+\+|---)' || true)" \
        != "$(git diff --no-ext-diff -U0 "$new_base" "$now_tree" -- "$changed_file" | grep -E '^[+-]' | grep -vE '^(\+\+\+|---)' || true)" ]; then
        printf '%s\n' "$changed_file"
      fi
    done < <(git -c core.quotePath=false diff --name-only "$before_tree" "$now_tree")
  else
    git -c core.quotePath=false diff --name-only "$before_tree" "$now_tree"
  fi
}

# Prints what the fixes (round 1's content to $2) add to round 1's footprint: files the branch edited
# outside round 1's changed files that are not tests (a fix brings its test), and kinds of risk
# (pass-size.sh) round 1's diff did not have. A fix inside an auth or payments change asks nothing new.
get_widened_footprint() {
  local pass_dir=$1 tree=$2 round_one=$1/round-1 round_one_tree outside_files fix_diff fix_files round_one_risks fix_risks new_risks
  round_one_tree=$(sed -n 's/^TREE=//p' "$round_one/meta.env" 2>/dev/null | head -n 1 || true)
  [ -n "$round_one_tree" ] || return 0
  [ "$round_one_tree" != "$tree" ] || return 0
  [ -f "$round_one/changed-files.txt" ] || return 0
  fix_files=$(mktemp)
  list_own_changed_files "$round_one_tree" "$tree" "$round_one/meta.env" > "$fix_files"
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

# Prints the kinds of risk pass-size.sh reports for <diff> and <changed-files>, one per line, without the path
# it names; "pass-size.sh failed" when it cannot run, so the person is asked rather than the check skipped.
list_risk_kinds() {
  local report
  report=$(bash "$reviewer_scripts/pass-size.sh" "$1" "$2" "$(git rev-parse --show-toplevel)" 2>/dev/null) || report="risk: pass-size.sh failed"
  printf '%s\n' "$report" | sed -n 's/^risk: //p' | grep -vx none | sed -E 's/ \(.*\)$//' | sort -u
}

# Prints what was dismissed or moved instead of fixed, so the person sees each reason with the diff.
list_unfixed_findings() {
  local record unfixed
  unfixed=$(
    for record in "$1/fixes.txt" "$1/final.txt"; do
      [ ! -f "$record" ] || awk -F '\t' '$1 ~ /^(dismissed|moved)$/ { printf "  %s: %s (%s)\n", $1, $2, $3 }' "$record"
    done | sort -u
  )
  [ -z "$unfixed" ] || printf 'Not fixed; show the person each with the diff:\n%s\n' "$unfixed"
}

write_record() {
  local rounds="" open="" pass_dir="" size="" tree="" rounds_limited="" scope_approved="" widened="" round dir problems=() unsettled=() item clean=no meta_tree settled_from="" listed changed_file rounds_exhausted own_changed on_remote=no branch
  while [ "$#" -gt 0 ]; do
    [ "$#" -ge 2 ] || usage
    case "$1" in
      --rounds) rounds=$2 ;;
      --open) open=$2 ;;
      --pass) pass_dir=$2 ;;
      --size) size=$2 ;;
      --tree) tree=$2 ;;
      --rounds-limited) rounds_limited=$(printf '%s' "$2" | tr '\t\n' '  ') ;;
      --scope-approved) scope_approved=$(printf '%s' "$2" | tr '\t\n' '  ') ;;
      *) usage ;;
    esac
    shift 2
  done
  grep -Eqx '[1-9]' <<< "$rounds" || { echo "self-correct-record: --rounds is the count of rounds, 1 to $MAX_ROUNDS" >&2; exit 2; }
  [ "$rounds" -le "$MAX_ROUNDS" ] || { echo "self-correct-record: at most $MAX_ROUNDS rounds: past that the fixes keep making findings, so stop and ask the person whether the approach is wrong" >&2; exit 2; }
  grep -Eqx '[0-9]+' <<< "$open" || { echo "self-correct-record: --open is a count" >&2; exit 2; }
  case "$size" in '' | small | full) ;; *) echo "self-correct-record: --size is small or full" >&2; exit 2 ;; esac
  [ -d "$pass_dir" ] || { echo "self-correct-record: --pass <dir> is the pass folder" >&2; exit 2; }
  [ -n "$tree" ] || tree=$(bash "$reviewer_scripts/tree-hash.sh") || exit 1
  is_tree_hash "$tree" || { echo "self-correct-record: $tree is not a tree hash" >&2; exit 2; }

  # The last review round is the limit (MAX_ROUNDS) or the round the person said to stop at: after it, final.txt settles the findings.
  rounds_exhausted=false
  if [ "$rounds" -eq "$MAX_ROUNDS" ] || [ -n "$rounds_limited" ]; then rounds_exhausted=true; fi
  if [ "$rounds" -eq 1 ] && ! $rounds_exhausted && branch=$(git symbolic-ref --short -q HEAD) && is_branch_on_remote . "$branch"; then rounds_exhausted=true; on_remote=yes; fi

  for ((round = 1; round <= rounds; round++)); do
    dir=$pass_dir/round-$round
    if [ -z "$(ls -A "$dir/verdicts" 2>/dev/null)" ]; then
      problems+=("round-$round: no verdict blocks in round-$round/verdicts/")
    fi
    if ! grep -qs '^SOURCE: verify-topic-blocks.sh' "$dir/verdicts/verification.txt"; then
      problems+=("round-$round: no verdicts/verification.txt from verify-topic-blocks.sh: run it on the round and save its passing output there")
    fi
  done
  if { [ "$rounds" -gt 1 ] || [ "$open" -gt 0 ]; } && [ ! -f "$pass_dir/fixes.txt" ]; then
    problems+=("no fixes.txt: a line per finding (fixed, mechanical, dismissed, moved, asked or open) is the record of what the rounds fixed")
  fi
  check_fixes_record "$pass_dir" "$open" "$tree"
  check_final_record "$pass_dir"
  for ((round = 2; round <= rounds; round++)); do
    check_fresh_judge "$pass_dir" "$round"
    check_uses_record "$pass_dir" "$round"
  done
  meta_tree=$(sed -n 's/^TREE=//p' "$pass_dir/round-$rounds/meta.env" 2>/dev/null | head -n 1 || true)
  if [ -n "$meta_tree" ] && [ "$meta_tree" != "$tree" ]; then
    own_changed=$(list_own_changed_files "$meta_tree" "$tree" "$pass_dir/round-$rounds/meta.env")
    if [ -z "$own_changed" ]; then
      :
    elif $rounds_exhausted && [ -f "$pass_dir/final.txt" ]; then
      settled_from=$meta_tree
      listed=$(awk -F '\t' '$1 == "fixed" && $3 != "" { print $3 }' "$pass_dir/final.txt")
      while IFS= read -r changed_file; do
        [ -n "$changed_file" ] || continue
        grep -qxF -- "$changed_file" <<< "$listed" || problems+=("$changed_file changed after round $rounds but no final.txt fixed line names it (fixed<TAB>finding<TAB>$changed_file): round $rounds is the last review round, so every edit since must settle a finding listed there")
      done <<< "$own_changed"
      if [ "$on_remote" = yes ]; then
        [ -f "$pass_dir/fixes.txt" ] || problems+=("no fixes.txt: each fix since round 1 is a fixed line naming the test that fails when it is broken")
        check_uses_record "$pass_dir" 1
      fi
    else
      problems+=("the content changed after round $rounds reviewed it (its TREE is $meta_tree, the content is $tree): review the delta as another round, within the $MAX_ROUNDS-round limit; after the last round, settle the findings in final.txt instead")
    fi
  fi
  widened=$(get_widened_footprint "$pass_dir" "$tree")
  if [ -n "$widened" ] && [ -z "$scope_approved" ]; then
    problems+=("the fixes reach past round 1's change; show the person these and pass their words as --scope-approved \"<their words>\":")
    while IFS= read -r line; do problems+=("  $line"); done <<< "$widened"
  fi
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "self-correct-record: refused; the pass folder does not show the rounds ran:" >&2
    printf '  %s\n' "${problems[@]}" >&2
    exit 1
  fi

  # Every finding and broken use is named by a line that says what became of it, or it is unsettled.
  while IFS= read -r item; do
    [ -z "$item" ] || unsettled+=("$item")
  done < <(
    for ((round = 1; round < rounds; round++)); do
      list_unnamed_items <(list_round_items "$pass_dir/round-$round") <(grep -v '^writer' "$pass_dir/fixes.txt")
    done
    list_unnamed_items <(list_round_items "$pass_dir/round-$rounds") <(list_last_round_outcomes "$pass_dir" "$rounds" "$rounds_exhausted")
  )
  [ "${#unsettled[@]}" -gt 0 ] || clean=yes
  mkdir -p "$records_dir"
  {
    printf 'tree=%s\ndate=%s\nrounds=%s\nopen=%s\nclean=%s\npass=%s\n' "$tree" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$rounds" "$open" "$clean" "$pass_dir"
    [ -z "$size" ] || printf 'size=%s\n' "$size"
    [ -z "$settled_from" ] || printf 'settled_from=%s\n' "$settled_from"
    [ "$on_remote" = no ] || printf 'on_remote=yes\n'
    [ -z "$rounds_limited" ] || printf 'rounds_limited=%s\n' "$rounds_limited"
    [ -z "$widened" ] || printf 'scope_approved=%s\n' "$scope_approved"
    [ "$clean" = yes ] || printf 'unsettled=%s\n' "${unsettled[@]}"
  } > "$records_dir/$tree"
  echo "self-correct record written: $records_dir/$tree (clean=$clean)"
  if [ "$clean" = no ]; then
    echo "The review is not closed. Settle each of these: fix it, drop it with its reason (dismissed), or move it to a named ticket or pull request (moved). Ask the person only about one that the code, the ticket and the history cannot settle, with what you checked and your pick:" >&2
    printf '  %s\n' "${unsettled[@]}" >&2
    return 1
  fi
  list_unfixed_findings "$pass_dir"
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
    changed_lines=$(git diff -U0 "$1" "$2" -- "$changed_path" | sed '1,/^@@/d' | grep -E '^[-+]') || return 1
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

# find_reviewed_push <base>: prints the tree of the newest pushed commit of this branch with a clean record.
find_reviewed_push() {
  local branch pushed_ref commit_tree
  branch=$(git symbolic-ref --short -q HEAD) || return 0
  pushed_ref=refs/remotes/$(get_push_remote . "$branch")/$branch
  git rev-parse --verify --quiet "$pushed_ref^{commit}" >/dev/null || return 0
  while IFS= read -r commit_tree; do
    if check_record "$commit_tree" --clean >/dev/null; then echo "$commit_tree"; return 0; fi
  done < <(git log --format=%T "$1..$pushed_ref")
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
  check) [ "$#" -ge 2 ] || usage; shift; check_record "$@" ;;
  reviewed-push) [ "$#" -eq 2 ] || usage; git rev-parse --verify --quiet "$2^{commit}" >/dev/null || { echo "self-correct-record: base not found: $2" >&2; exit 2; }; find_reviewed_push "$2" ;;
  *) usage ;;
esac

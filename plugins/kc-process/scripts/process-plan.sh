#!/usr/bin/env bash
# The person's plan for one branch's process steps (kc-process:do-a-task), kept in the branch's shape file
# (kc-engineer:shape-the-change) so design and steps are proposed together and one reply approves both. There is
# no second plan file. The guards read the plan from here: a skip the person agreed to is not asked for again
# step by step.
#
# Shape file: $(git rev-parse --git-path kc-shape)/<branch>.md. The lines this script reads:
#   - [x] §SH17 approval: "<the person's reply, quoted exactly>"
#   - path: <path prefix the work stays inside>                   (one or more)
#   - step <step>: <value> | reason: <why>                         (every step below, once)
#   - follows: <absolute path of an approved plan's shape file>   (optional)
# With a follows line the approval words may have been typed at any time in the session, so one approval covers each
# branch of a task, in any repo: the followed plan passes check, is stamped with its plan lines, quotes the same words
# and follows no other plan. A follower's steps were not shown to the person, so its review and qa are never
# weaker than the followed plan's.
# The approval stands for the plan the person saw: the first time it is confirmed, the plan's path and step lines are
# stamped (<shape file>.stamp), and a later change to them voids the approval until the person types it again.
# The stamp's later lines keep the words of each approval confirmed, oldest first, for feedback-queue.sh.
# Steps and values:
#   review   0 | 1       the self-correct review; 0 skips the pass, its receipt and its commit record (an older 2 reads as 1)
#   qa       do | skip   the QA pass (an older plan names it walk; it still counts)
#   video    do | skip   the how-to-test video (only a visual change gets one)
# A "step rework:" line of an older plan is ignored.
# Merging is never a step: it keeps its own approval.
#
# Usage: process-plan.sh check <shape file>
#          Exits 0 when the file has the approval line, a path and every step with a valid value and a
#          reason; else prints one problem per line and exits 1.
#        process-plan.sh value <step> [--dir <dir>] [--transcript <session transcript>]
#          Prints the step's value and exits 0 when the branch's plan passes check, its approval words are
#          the whole of a message the person typed on this branch (user_approved, and feedback-ledger.sh
#          typed-reply) and every file the branch changes is inside its paths. Exits 1 otherwise: no plan,
#          not approved, or the work grew past what was approved, so every step is asked again.
#        process-plan.sh approved [--dir <dir>] [--transcript <file>] [--target <file>]
#          The edit guard (kc-engineer's guard-shape.sh): exits 0 when the plan is approved as for value and
#          the target file (and every changed file) is inside its paths; else prints the problem and exits 1.
#        process-plan.sh qa <k> [--dir <dir>] [--transcript <file>]
#          Exits 0 when QA pass <k> on one change's content (qa-flag.sh asks) is inside the plan: the qa step is "do" for
#          1 pass or "skip" for none, plus one for each typed "approve extra QA" (the older "approve extra walk"
#          and subcommand `walks` still work), or the branch has no plan file; else prints the block message and exits 1.
#        process-plan.sh approval-words [--dir <dir>]
#          Prints the words of every approval confirmed for the plan, one per line, oldest first; with none kept, the
#          words quoted on the approval line; with no plan, the words that approved the branch's look-back
#          (feedback-ledger.sh approval); or nothing.
#        process-plan.sh path [--dir <dir>]
#          Prints where the shape file of the branch checked out in <dir> goes; exits 1 with no branch.
#        Exit 2 on a usage error.
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

readonly STEP_VALUES='review:0|1 qa:do|skip video:do|skip'
readonly EXTRA_QA_PHRASE='approve extra QA'
readonly OLD_EXTRA_QA_PHRASE='approve extra walk'
# An older shape file names the QA step walk: the step reads as qa, so its approval and stamp stand.
# shellcheck disable=SC2016 # awk program text, not shell
readonly OLDER_QA_STEP_ROW='(s == "qa" && $2 == "walk")'
# shellcheck disable=SC2016 # awk program text, not shell
readonly STEP_ROW_MATCH='$1 == "step" && ($2 == s || '"$OLDER_QA_STEP_ROW"')'

usage() {
  echo "usage: $(basename "$0") check <shape file> | value <step> | approved | qa <k> [--dir <dir>] [--transcript <file>] [--target <file>] | approval-words [--dir <dir>] | path [--dir <dir>]" >&2
  exit 2
}

# get_allowed_values <step>: prints the step's values as an extended regex alternation, or nothing.
get_allowed_values() {
  local pair
  [ "$1" != walk ] || set -- qa
  for pair in $STEP_VALUES; do
    [ "${pair%%:*}" = "$1" ] && { printf '%s' "${pair#*:}"; return 0; }
  done
}

# get_plan_file <dir>: prints the shape file path of the branch checked out in <dir>; fails on no branch.
get_plan_file() {
  local branch
  branch=$(git -C "$1" symbolic-ref --short -q HEAD 2>/dev/null) || return 1
  git -C "$1" rev-parse --path-format=absolute --git-path "kc-shape/$branch.md" 2>/dev/null
}

# get_approval_words <shape file>: the words quoted on the approval line, or nothing.
get_approval_words() {
  grep -E '^[[:space:]]*- \[[xX]\] §SH17 approval: "' "$1" 2>/dev/null | head -n 1 | sed -E 's/^[^"]*"([^"]*)".*$/\1/'
}

# read_plan <shape file>: prints the plan lines as tab-separated rows: path<TAB><prefix> and
# step<TAB><name><TAB><value><TAB><reason>.
read_plan() {
  awk '
    function trim(text) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", text); return text }
    /^[[:space:]]*- step [A-Za-z]+:/ {
      line = $0; sub(/^[[:space:]]*- step /, "", line)
      name = line; sub(/:.*$/, "", name)
      rest = line; sub(/^[^:]*:/, "", rest)
      cut = index(rest, "|")
      value = (cut ? substr(rest, 1, cut - 1) : rest)
      reason = (cut ? trim(substr(rest, cut + 1)) : ""); sub(/^[Rr]eason:[[:space:]]*/, "", reason)
      printf "step\t%s\t%s\t%s\n", name, trim(value), trim(reason)
      next
    }
    /^[[:space:]]*- path:/ { prefix = $0; sub(/^[[:space:]]*- path:/, "", prefix); print "path\t" trim(prefix) }
  ' "$1"
}

# An older plan may set two review rounds: there is one review.
read_step_value() { if [ "$1" = review ] && [ "$2" = 2 ]; then echo 1; else printf '%s\n' "$2"; fi; }

check_plan() {
  local plan_file=$1 pair step allowed rows row_count step_value reason problems name
  [ -f "$plan_file" ] || { echo "no shape file at $plan_file"; return 1; }
  rows=$(read_plan "$plan_file")
  problems=$(
    [ -n "$(get_approval_words "$plan_file" | tr -d '[:space:]')" ] || echo 'no approval line (- [x] §SH17 approval: "<the person'"'"'s words>")'
    printf '%s\n' "$rows" | awk -F'\t' '$1 == "path" && $2 != "" { found = 1 } END { exit !found }' || echo 'no "- path: <path prefix>" line'
    for pair in $STEP_VALUES; do
      step=${pair%%:*}
      allowed=${pair#*:}
      row_count=$(printf '%s\n' "$rows" | awk -F'\t' -v s="$step" "$STEP_ROW_MATCH" | wc -l | tr -d ' ')
      if [ "$row_count" != 1 ]; then
        echo "step $step: $row_count lines, need exactly 1 (- step $step: <value> | reason: <why>)"
        continue
      fi
      step_value=$(printf '%s\n' "$rows" | awk -F'\t' -v s="$step" "$STEP_ROW_MATCH { print \$3 }")
      reason=$(printf '%s\n' "$rows" | awk -F'\t' -v s="$step" "$STEP_ROW_MATCH { print \$4 }")
      step_value=$(read_step_value "$step" "$step_value")
      printf '%s\n' "$step_value" | grep -Eqx "$allowed" || echo "step $step: value '$step_value' is not one of $allowed"
      printf '%s' "$reason" | grep -q '[^[:space:]]' || echo "step $step: no reason"
    done
    for name in $(printf '%s\n' "$rows" | awk -F'\t' '$1 == "step" { print $2 }' | sort -u); do
      [ "$name" != rework ] || continue
      [ -n "$(get_allowed_values "$name")" ] || echo "step $name: not a plan step (review, qa, video)"
    done
  )
  [ -z "$problems" ] || { printf '%s\n' "$problems"; return 1; }
}

# list_changed_files <dir>: every file the branch changes since its base, committed, staged, unstaged
# or untracked.
list_changed_files() {
  local dir=$1 base merge_base
  base=$(get_default_branch_ref "$dir")
  if [ -n "$base" ] && merge_base=$(git -C "$dir" merge-base "$base" HEAD 2>/dev/null); then
    git -C "$dir" diff --name-only "$merge_base"
  else
    git -C "$dir" diff --name-only HEAD 2>/dev/null
  fi
  git -C "$dir" ls-files --others --exclude-standard
}

# get_repo_relative_path <dir> <path>: <path> (absolute, or relative to <dir>) as a path from the repo root.
get_repo_relative_path() {
  local dir=$1 path=$2 top folder rest=""
  top=$(cd -P "$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null && pwd -P) || return 1
  case "$path" in /*) ;; *) path=$dir/$path ;; esac
  folder=$path
  while [ ! -d "$folder" ] && [ "$folder" != / ]; do rest=/$(basename "$folder")$rest; folder=$(dirname "$folder"); done
  path=$(cd -P "$folder" 2>/dev/null && pwd -P)$rest
  printf '%s\n' "${path#"$top"/}"
}

# get_first_outside_path <plan file> <dir> [<target>]: prints the first changed file (or the target) that starts with no
# path prefix of the plan; nothing when all are inside.
get_first_outside_path() {
  local plan_file=$1 dir=$2 target=${3:-}
  { list_changed_files "$dir"; [ -z "$target" ] || get_repo_relative_path "$dir" "$target"; } | sort -u | awk -F'\t' '
    NR == FNR { if ($1 == "path" && $2 != "") prefixes[++count] = $2; next }
    $0 == "" { next }
    {
      inside = 0
      for (i = 1; i <= count; i++) if (index($0, prefixes[i]) == 1) { inside = 1; break }
      if (!inside) { print; exit }
    }' <(read_plan "$plan_file") -
}

# parse_dir_options <option>...: sets dir, transcript and target from --dir, --transcript and --target.
parse_dir_options() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dir) [ "$#" -ge 2 ] || usage; dir=$2; shift 2 ;;
      --transcript) [ "$#" -ge 2 ] || usage; transcript=$2; shift 2 ;;
      --target) [ "$#" -ge 2 ] || usage; target=$2; shift 2 ;;
      *) usage ;;
    esac
  done
}

# get_plan_edit_problem <plan file> <dir> <transcript>: prints a problem when the plan's path and step lines changed
# after the person approved them, nothing otherwise. The approval stands for the plan the person saw, so the first
# time an approval is confirmed here the plan is stamped (<shape file>.stamp: a hash of the approval words, how many
# typed messages hold them, and a hash of the plan lines; then each approval's words, a line each); later the same
# approval with other plan lines is void.
# A new typed message holding the words (or other words) is a new approval and is stamped afresh.
get_plan_edit_problem() {
  local plan_file=$1 dir=$2 transcript=$3 stamp words typed approval_key plan_hash stamped_key="" stamped_plan=""
  stamp=${plan_file%.md}.stamp
  words=$(get_approval_words "$plan_file")
  # A follows plan is approved once, with the plan it follows: messages typed later do not stamp it afresh.
  if [ -n "$(get_followed_plan "$plan_file")" ]; then typed=follows; else typed=$(count_typed_phrase "$transcript" "$words" "$dir"); fi
  approval_key=$(printf '%s %s' "$words" "$typed" | git hash-object --stdin)
  plan_hash=$(read_plan "$plan_file" | git hash-object --stdin)
  if [ -f "$stamp" ]; then
    read -r stamped_key stamped_plan < "$stamp" || true
    if [ "$stamped_key" = "$approval_key" ]; then
      [ "$stamped_plan" = "$plan_hash" ] || printf 'the plan lines (path and step) in %s changed after the person approved them, so the approval is void: put the approved lines back, or propose the changed plan and wait for the person to type their approval again\n' "$plan_file"
      return 0
    fi
  fi
  local kept_words
  kept_words=$({ [ ! -f "$stamp" ] || tail -n +2 "$stamp"; printf '%s\n' "$words"; } | awk 'NF && !seen[$0]++')
  { printf '%s %s\n%s\n' "$approval_key" "$plan_hash" "$kept_words" > "$stamp"; } 2>/dev/null \
    || echo "process-plan: could not write the approval stamp $stamp, so a later edit of the approved plan will not be caught" >&2
}

# get_followed_plan <plan file>: the path on the follows line, or nothing.
get_followed_plan() {
  sed -n 's/^[[:space:]]*- follows:[[:space:]]*//p' "$1" | head -n 1 | sed 's/[[:space:]]*$//'
}

# get_follow_problem <followed plan> <this plan's words> <this plan>: prints what keeps the followed plan from carrying the
# approval, or nothing.
get_follow_problem() {
  local followed=$1 words=$2 plan_file=$3 stamped_plan="" step own_value followed_value
  case "$followed" in /*) ;; *) printf 'the follows line needs the absolute path of a shape file, not %s\n' "$followed"; return 0 ;; esac
  if ! check_plan "$followed" >/dev/null; then printf 'the followed plan %s does not pass check\n' "$followed"; return 0; fi
  if [ -n "$(get_followed_plan "$followed")" ]; then
    printf 'the followed plan %s follows another plan itself: name the first plan\n' "$followed"
    return 0
  fi
  [ ! -f "${followed%.md}.stamp" ] || read -r _ stamped_plan < "${followed%.md}.stamp" || true
  if [ "$stamped_plan" != "$(read_plan "$followed" | git hash-object --stdin)" ]; then
    printf 'the followed plan %s was never approved as it stands (no stamp for its plan lines)\n' "$followed"
    return 0
  fi
  [ "$(get_approval_words "$followed")" = "$words" ] || { printf 'the followed plan %s quotes other approval words\n' "$followed"; return 0; }
  for step in review qa; do
    followed_value=$(get_step_value "$followed" "$step")
    own_value=$(get_step_value "$plan_file" "$step")
    case "$step:$followed_value:$own_value" in
      review:1:0 | qa:do:skip) printf 'step %s is %s here, weaker than the %s of the followed plan %s: copy the followed value\n' "$step" "$own_value" "$followed_value" "$followed" ;;
    esac
  done
}

# get_step_value <plan file> <step>: the value the plan gives the step.
get_step_value() {
  read_step_value "$2" "$(read_plan "$1" | awk -F'\t' -v s="$2" "$STEP_ROW_MATCH { print \$3 }")"
}

# get_plan_problem <plan file> <dir> <transcript> [<target>]: prints what keeps the plan from standing, or nothing
# when it is complete, approved in words the person typed, and the work is inside its paths.
get_plan_problem() {
  local plan_file=$1 dir=$2 transcript=$3 target=${4:-} problems words problem followed
  problems=$(check_plan "$plan_file") || { printf 'the plan in %s is incomplete:\n%s\n' "$plan_file" "$problems"; return 0; }
  words=$(get_approval_words "$plan_file")
  if [ -z "$transcript" ] || [ ! -r "$transcript" ]; then
    printf 'the session transcript (%s) cannot be read, so the approval "%s" cannot be checked\n' "${transcript:-none given}" "$words"
    return 0
  fi
  # Typed on this branch, and the whole of one message the person typed, so a word that sits inside any
  # message, or a message another session relayed, is not enough.
  followed=$(get_followed_plan "$plan_file")
  if [ -n "$followed" ]; then
    problem=$(get_follow_problem "$followed" "$words" "$plan_file")
    if [ -n "$problem" ]; then printf '%s\n' "$problem"; return 0; fi
    if ! bash "$scripts_dir/feedback-ledger.sh" typed-reply "$transcript" "$words" >/dev/null 2>&1; then
      printf 'the approval "%s" is not the whole of a message the person typed in this session\n' "$words"
      return 0
    fi
  elif ! user_approved "$transcript" "$words" "$dir" || ! bash "$scripts_dir/feedback-ledger.sh" typed-reply "$transcript" "$words" >/dev/null 2>&1; then
    printf 'the approval "%s" is not the whole of a message the person typed on this branch\n' "$words"
    return 0
  fi
  problem=$(get_plan_edit_problem "$plan_file" "$dir" "$transcript")
  if [ -n "$problem" ]; then printf '%s\n' "$problem"; return 0; fi
  outside=$(get_first_outside_path "$plan_file" "$dir" "$target")
  [ -z "$outside" ] || printf 'the plan has grown: %s is outside the approved paths, so the approval is void\n' "$outside"
}

print_value() {
  local step=$1 dir=. transcript="" target="" plan_file
  shift
  parse_dir_options "$@"
  [ -n "$(get_allowed_values "$step")" ] || usage
  plan_file=$(get_plan_file "$dir") || return 1
  [ -z "$(get_plan_problem "$plan_file" "$dir" "$transcript")" ] || return 1
  get_step_value "$plan_file" "$step"
}

print_approved() {
  local dir=. transcript="" target="" plan_file problem
  parse_dir_options "$@"
  plan_file=$(get_plan_file "$dir") || return 0
  if [ ! -f "$plan_file" ]; then printf 'no shape file at %s\n' "$plan_file"; return 1; fi
  problem=$(get_plan_problem "$plan_file" "$dir" "$transcript" "$target")
  [ -z "$problem" ] || { printf '%s\n' "$problem"; return 1; }
}

# print_qa <pass number> [options]: exits 0 when that QA pass is inside the approved plan's count (do is 1, skip 0, plus
# one for each typed extra phrase) or the branch has no plan file; else prints the block message and exits 1.
print_qa() {
  local pass_number=$1 dir=. transcript="" target="" plan_file problem count typed_extra_count
  shift
  parse_dir_options "$@"
  plan_file=$(get_plan_file "$dir") || return 0
  [ -f "$plan_file" ] || return 0
  problem=$(get_plan_problem "$plan_file" "$dir" "$transcript")
  if [ -n "$problem" ]; then printf 'No approved plan: %s\n' "$problem"; return 1; fi
  count=$(read_plan "$plan_file" | awk -F'\t' -v s=qa "$STEP_ROW_MATCH { print (\$3 == \"do\" ? 1 : 0) }")
  typed_extra_count=$(($(count_whole_typed_messages "$transcript" "$EXTRA_QA_PHRASE" "$dir") + $(count_whole_typed_messages "$transcript" "$OLD_EXTRA_QA_PHRASE" "$dir")))
  [ "$pass_number" -le $((count + typed_extra_count)) ] && return 0
  printf 'Blocked: the plan you approved sets %s QA run%s, and this would start QA run %s. Why are you trying this? If there'"'"'s a real reason the plan didn'"'"'t foresee, stop and ask the engineer, giving that reason; they can allow it by typing "%s". Otherwise skip this step and carry on with the rest of the work.\n' \
    "$count" "$([ "$count" = 1 ] || echo s)" "$pass_number" "$EXTRA_QA_PHRASE"
  return 1
}

# get_look_back_words <dir>: the words that approved the look-back of the branch checked out in <dir>, or nothing.
get_look_back_words() {
  local branch engineer_root
  branch=$(git -C "$1" symbolic-ref --short -q HEAD)
  engineer_root=$(kit_plugin_root kc-engineer) || return 0
  # shellcheck source=../../kc-engineer/scripts/lib/ledger-dir.sh
  . "$engineer_root/scripts/lib/ledger-dir.sh"
  bash "$scripts_dir/feedback-ledger.sh" approval "$(get_ledger_dir "$1" "$branch")/lookback-feedback.tsv" 2>/dev/null
}

print_approval_words() {
  local dir=. transcript="" target="" plan_file stamp words=""
  parse_dir_options "$@"
  plan_file=$(get_plan_file "$dir") || return 0
  stamp=${plan_file%.md}.stamp
  [ ! -f "$stamp" ] || words=$(tail -n +2 "$stamp")
  [ -n "$words" ] || words=$(get_approval_words "$plan_file")
  [ -n "$words" ] || words=$(get_look_back_words "$dir") || return 0
  [ -z "$words" ] || printf '%s\n' "$words"
}

print_path() {
  local dir=. transcript="" target=""
  parse_dir_options "$@"
  get_plan_file "$dir"
}

[ "$#" -ge 1 ] || usage
case "$1" in
  check) [ "$#" -eq 2 ] || usage; check_plan "$2" ;;
  value) [ "$#" -ge 2 ] || usage; shift; print_value "$@" ;;
  approved) shift; print_approved "$@" ;;
  qa | walks) [ "$#" -ge 2 ] || usage; shift; print_qa "$@" ;;
  approval-words) shift; print_approval_words "$@" ;;
  path) shift; print_path "$@" ;;
  *) usage ;;
esac

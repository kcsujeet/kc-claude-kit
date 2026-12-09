#!/usr/bin/env bash
# The person's plan for one branch's process steps (kc-process:do-a-task step 2): before work starts,
# Claude proposes which steps the work gets and which it skips, each with a reason, and asks once. The
# approved plan is a file the guards read, so a skip the person agreed to is not asked for again step
# by step.
#
# Plan file: $(git rev-parse --git-path kc-plan)/<branch, with / as ->.tsv, tab-separated lines:
#   approved<TAB><the person's reply, quoted exactly>
#   scope<TAB><path prefix the work stays inside>      (one or more)
#   <step><TAB><value><TAB><reason>                    (every step below, once)
# Steps and values:
#   review   0 | 1 | 2   self-correct rounds; 0 skips the pass, its receipt and its commit record
#   walk     do | skip   the QA walk
#   video    do | skip   the how-to-test video (only a visual change gets one)
#   ledger   do | skip   the look-back ledger on a lesson PR
#   rework   do | skip   a fix may rewrite an earlier round's fix
# Merging is never a step: it keeps its own approval.
#
# Usage: process-plan.sh check <plan file>
#          Exits 0 when the file has the approved line, a scope and every step with a valid value
#          and a reason; else prints one problem per line and exits 1.
#        process-plan.sh value <step> [--dir <dir>] [--transcript <session transcript>]
#          Prints the step's value and exits 0 when the branch's plan passes check, its approved words
#          are the whole of a message the person typed on this branch (user_approved, and
#          feedback-ledger.sh approval), and every file the branch
#          changes is inside its scope. Exits 1 otherwise: no plan, not approved, or the work grew past
#          what was approved, so every step is asked again. Exits 2 on a usage error.
#        process-plan.sh path [--dir <dir>]
#          Prints where the plan file of the branch checked out in <dir> goes; exits 1 with no branch.
set -u

scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

readonly STEP_VALUES='review:0|1|2 walk:do|skip video:do|skip ledger:do|skip rework:do|skip'

usage() {
  echo "usage: $(basename "$0") check <plan file> | value <step> [--dir <dir>] [--transcript <file>] | path [--dir <dir>]" >&2
  exit 2
}

# get_allowed_values <step>: prints the step's values as an extended regex alternation, or nothing.
get_allowed_values() {
  local pair
  for pair in $STEP_VALUES; do
    [ "${pair%%:*}" = "$1" ] && { printf '%s' "${pair#*:}"; return 0; }
  done
}

# get_plan_file <dir>: prints the plan path of the branch checked out in <dir>; fails on no branch.
get_plan_file() {
  local branch git_path
  branch=$(git -C "$1" symbolic-ref --short -q HEAD 2>/dev/null) || return 1
  git_path=$(git -C "$1" rev-parse --path-format=absolute --git-path kc-plan 2>/dev/null) || return 1
  printf '%s/%s.tsv\n' "$git_path" "${branch//\//-}"
}

check_plan() {
  local plan_file=$1 pair step allowed line_count value problems
  [ -f "$plan_file" ] || { echo "no plan file at $plan_file"; return 1; }
  problems=$(
    awk -F'\t' '
      $1 == "approved" && $2 ~ /[^[:space:]]/ { approved = 1 }
      $1 == "scope" && $2 ~ /[^[:space:]]/ { scope = 1 }
      END {
        if (!approved) print "no approved<TAB><the person'"'"'s words> line"
        if (!scope) print "no scope<TAB><path prefix> line"
      }' "$plan_file"
    for pair in $STEP_VALUES; do
      step=${pair%%:*}
      allowed=${pair#*:}
      line_count=$(awk -F'\t' -v s="$step" '$1 == s' "$plan_file" | wc -l | tr -d ' ')
      if [ "$line_count" != 1 ]; then
        echo "step $step: $line_count lines, need exactly 1"
        continue
      fi
      value=$(awk -F'\t' -v s="$step" '$1 == s { print $2 }' "$plan_file")
      printf '%s\n' "$value" | grep -Eqx "$allowed" || echo "step $step: value '$value' is not one of $allowed"
      awk -F'\t' -v s="$step" '$1 == s && $3 !~ /[^[:space:]]/ { reason_missing = 1 } END { exit !reason_missing }' "$plan_file" \
        && echo "step $step: no reason"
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

# is_inside_scope <plan file> <dir>: succeeds when every changed file starts with a scope prefix.
is_inside_scope() {
  local plan_file=$1 dir=$2
  list_changed_files "$dir" | sort -u | awk -F'\t' '
    NR == FNR { if ($1 == "scope" && $2 != "") prefixes[++count] = $2; next }
    $0 == "" { next }
    {
      inside = 0
      for (i = 1; i <= count; i++) if (index($0, prefixes[i]) == 1) { inside = 1; break }
      if (!inside) { outside = 1; exit }
    }
    END { exit outside }' "$plan_file" -
}

# parse_dir_options <option>...: sets dir and transcript from --dir and --transcript.
parse_dir_options() {
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dir) [ "$#" -ge 2 ] || usage; dir=$2; shift 2 ;;
      --transcript) [ "$#" -ge 2 ] || usage; transcript=$2; shift 2 ;;
      *) usage ;;
    esac
  done
}

print_value() {
  local step=$1 dir=. transcript="" plan_file words
  shift
  parse_dir_options "$@"
  [ -n "$(get_allowed_values "$step")" ] || usage
  plan_file=$(get_plan_file "$dir") || return 1
  check_plan "$plan_file" >/dev/null || return 1
  words=$(awk -F'\t' '$1 == "approved" { print $2; exit }' "$plan_file")
  # Typed on this branch, and the whole of one message the person typed (as a lesson ledger's approval
  # is judged), so a word that sits inside any message is not enough.
  user_approved "$transcript" "$words" "$dir" || return 1
  bash "$scripts_dir/feedback-ledger.sh" approval "$plan_file" "$transcript" >/dev/null 2>&1 || return 1
  is_inside_scope "$plan_file" "$dir" || return 1
  awk -F'\t' -v s="$step" '$1 == s { print $2 }' "$plan_file"
}

print_path() {
  local dir=. transcript=""
  parse_dir_options "$@"
  get_plan_file "$dir"
}

[ "$#" -ge 1 ] || usage
case "$1" in
  check) [ "$#" -eq 2 ] || usage; check_plan "$2" ;;
  value) [ "$#" -ge 2 ] || usage; shift; print_value "$@" ;;
  path) shift; print_path "$@" ;;
  *) usage ;;
esac

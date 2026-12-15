# shellcheck shell=bash
# shellcheck disable=SC2154 # $scripts is set by the sourcing test
# Test helper for the guards that read a branch's process plan (scripts/process-plan.sh, kept in the branch's shape
# file). Sourced after kc-reviewer's tests/lib/harness.sh (typed_entry) with $scripts set to kc-process/scripts.

# write_approved_plan <repo> <transcript> <path prefixes, space separated> <step> <step value>: writes the shape file of the branch
# checked out in <repo> with its plan, every other step at its default (review 1, the rest do), and a transcript in
# which the person typed the approval's words after the task.
write_approved_plan() {
  local repo=$1 transcript=$2 path_prefix=$3 step=$4 step_value=$5 plan_file words="yes, that plan" name default prefix
  plan_file=$(bash "$scripts/process-plan.sh" path --dir "$repo")
  mkdir -p "$(dirname "$plan_file")"
  # A plan written again is a new approval: process-plan.sh stamps it afresh (a stamp is kept per approval).
  rm -f "${plan_file%.md}.stamp"
  {
    printf '# Plan for the test\n\n- [x] §SH17 approval: "%s"\n\n## Plan\n\n' "$words"
    for prefix in $path_prefix; do printf -- '- path: %s\n' "$prefix"; done
    for name in review walk video rework; do
      default='do'
      [ "$name" != review ] || default=1
      [ "$name" != "$step" ] || default=$step_value
      printf -- '- step %s: %s | reason: planned for the test\n' "$name" "$default"
    done
  } > "$plan_file"
  { typed_entry "do the task"; typed_entry "$words"; } > "$transcript"
}

# shellcheck shell=bash
# shellcheck disable=SC2154 # $scripts is set by the sourcing test
# Test helper for the guards that read a branch's process plan (scripts/process-plan.sh). Sourced after
# kc-reviewer's tests/lib/harness.sh (typed_entry) with $scripts set to kc-process/scripts.

# write_approved_plan <repo> <transcript> <scope prefix> <step> <value>: writes the plan of the branch
# checked out in <repo>, every other step at its default (review 1, the rest do), and a transcript in
# which the person typed the plan's approved words after the task.
write_approved_plan() {
  local repo=$1 transcript=$2 scope=$3 step=$4 value=$5 plan_file words="yes, that plan" name default
  plan_file=$(bash "$scripts/process-plan.sh" path --dir "$repo")
  mkdir -p "$(dirname "$plan_file")"
  {
    printf 'approved\t%s\nscope\t%s\n' "$words" "$scope"
    for name in review walk video ledger rework; do
      default='do'
      [ "$name" != review ] || default=1
      [ "$name" != "$step" ] || default=$value
      printf '%s\t%s\tplanned for the test\n' "$name" "$default"
    done
  } > "$plan_file"
  { typed_entry "do the task"; typed_entry "$words"; } > "$transcript"
}

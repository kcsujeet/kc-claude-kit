#!/usr/bin/env bash
# Tests that every eval grader checking a finding was flagged reads the reviewers' own topic blocks
# in the run's trace (a `[FAIL] §<id>` box citing the file), never the wording of the chat report:
# a grader on words, or on a report the session writes by hand, passes or fails with how a run
# phrases it, so the eval flakes.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
evals_dir="$(dirname "$tests_dir")/evals"

# Prints each grader file that looks for a flagged finding (a flags-* regex grader, match contains)
# without reading a FAIL box from the trace.
get_word_graders() {
  local grader_file pattern
  for grader_file in "$1"/*/graders/flags-*.md; do
    [ -f "$grader_file" ] || continue
    grep -q '^type: regex' "$grader_file" || continue
    grep -q '^match: not_contains' "$grader_file" && continue
    pattern=$(sed -n 's/^pattern: //p' "$grader_file")
    if ! grep -qx 'target: trace' "$grader_file"; then echo "$grader_file"; continue; fi
    case $pattern in *'[FAIL\\] §('*) ;; *) echo "$grader_file" ;; esac
  done
}

expect_eq "every finding grader reads a FAIL box from the trace" "" "$(get_word_graders "$evals_dir")"

fixture_evals=$work_dir/evals
mkdir -p "$fixture_evals/case/graders"
printf -- '---\ntype: regex\ntarget: last_message\npattern: "cart\\\\.ts[^\\\\n]*(folder|crowded)"\n---\n' > "$fixture_evals/case/graders/flags-words.md"
printf -- '---\ntype: regex\ntarget: trace\npattern: "\\\\[FAIL\\\\] §(S23):.*?cart\\\\.ts:L?[0-9]+"\n---\n' > "$fixture_evals/case/graders/flags-box.md"
printf -- '---\ntype: regex\ntarget: last_message\npattern: "cart\\\\.ts"\nmatch: not_contains\n---\n' > "$fixture_evals/case/graders/flags-clean.md"
expect_eq "a grader on the report's wording is reported; one on a trace FAIL box and a not_contains one are not" "$fixture_evals/case/graders/flags-words.md" "$(get_word_graders "$fixture_evals")"

finish

#!/usr/bin/env bash
# Tests that every eval grader checking a finding was flagged keys on the finding line's file and box
# ids, as build-review-report.sh prints them, never on the finding's wording: a grader on words
# passes or fails with how a run phrases a finding, so the eval flakes.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
evals_dir="$(dirname "$tests_dir")/evals"

# Prints each grader file whose regex looks for a flagged finding (match: contains, the default)
# without a box id in the finding shape.
get_word_graders() {
  local grader_file pattern
  for grader_file in "$1"/*/graders/*.md; do
    grep -q '^type: regex' "$grader_file" || continue
    grep -q '^match: not_contains' "$grader_file" && continue
    pattern=$(sed -n 's/^pattern: //p' "$grader_file")
    case $pattern in *'(🔴|🟠|🟡)'*) ;; *) continue ;; esac
    case $pattern in *'`'*':L[0-9]+`'*'§'*) ;; *) echo "$grader_file" ;; esac
  done
}

expect_eq "every finding grader keys on file and box id" "" "$(get_word_graders "$evals_dir")"

fixture_evals=$work_dir/evals
mkdir -p "$fixture_evals/case/graders"
printf -- '---\ntype: regex\ntarget: last_message\npattern: "(^|\\\\n)- (🔴|🟠|🟡)[^\\\\n]*cart\\\\.ts[^\\\\n]*(folder|crowded)"\n---\n' > "$fixture_evals/case/graders/words.md"
# shellcheck disable=SC2016 # the backticks are the grader's literal text
printf -- '---\ntype: regex\ntarget: last_message\npattern: "(^|\\\\n)- (🔴|🟠|🟡) `[^`\\\\n]*cart\\\\.ts:L[0-9]+` \\\\([^)\\\\n]*§(S23)\\\\b"\n---\n' > "$fixture_evals/case/graders/ids.md"
printf -- '---\ntype: regex\ntarget: last_message\npattern: "(^|\\\\n)- (🔴|🟠|🟡)[^\\\\n]*cart\\\\.ts"\nmatch: not_contains\n---\n' > "$fixture_evals/case/graders/clean.md"
expect_eq "a grader on wording is reported; one on box ids and a not_contains one are not" "$fixture_evals/case/graders/words.md" "$(get_word_graders "$fixture_evals")"

finish

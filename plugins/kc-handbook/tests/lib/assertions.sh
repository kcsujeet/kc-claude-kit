# shellcheck shell=bash
# The assertions of the shell library tests: one line per case, then finish. Sourced by a test, never executed.
passes=0
failures=0

pass() { echo "ok   $1"; passes=$((passes + 1)); }
fail() { echo "FAIL $1"; shift; [ "$#" -eq 0 ] || printf '%s\n' "$@" | sed 's/^/     /'; failures=$((failures + 1)); }
expect_eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2" "got:      $3"; fi; }

# The last line of a test: prints the counts, and fails when a case did.
finish() {
  echo "$passes passed, $failures failed"
  [ "$failures" -eq 0 ]
}

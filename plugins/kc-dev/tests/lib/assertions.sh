# shellcheck shell=bash
# The small assertions the test scripts share. Sourced, never executed. A test counts `failures` itself and exits with it.
# shellcheck disable=SC2034  # read by the script that sources this file
failures=0
pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; shift; [ "$#" -eq 0 ] || printf '%s\n' "$@" | sed 's/^/     /'; failures=$((failures + 1)); }
expect_eq() { if [ "$2" = "$3" ]; then pass "$1"; else fail "$1" "expected: $2" "actual:   $3"; fi; }
expect_contains() { case "$3" in *"$2"*) pass "$1" ;; *) fail "$1" "missing: $2" "in: $3" ;; esac; }

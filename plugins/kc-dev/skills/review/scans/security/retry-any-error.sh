#!/usr/bin/env bash
# Added lines that run a job again after any error at all (Ruby `retry_on StandardError`, Python
# `autoretry_for=(Exception,)` or `retry_if_exception_type(Exception)`). Each hit gets a verdict on two questions:
#   - Can the job fail after it saved something (a lock released, a next job queued, a second email sent)? Then the
#     next run does that part again.
#   - Can one item fail every time? Then the last run has to skip and report it, or the rest are lost with it.
#
# Usage: retry-any-error.sh <diff-file|->
# Scans only the lines the diff adds, in source files that are not tests, and prints `path:line: text` per hit. A
# retry that names its errors is not listed. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"
kc_require_diff_arg "retry-any-error.sh" "${1:-}"

retry_pattern='^[[:space:]]*retry_on[ (]+([A-Za-z:]+,[[:space:]]*)*(::)?(StandardError|Exception)([^A-Za-z0-9_:]|$)|autoretry_for[[:space:]]*=[[:space:]]*[[(]([^])]*[^A-Za-z0-9_.])?(Base)?Exception([^A-Za-z0-9_]|$)|retry_if_exception_type\([[:space:]]*(\(|\[)?(Base)?Exception([^A-Za-z0-9_]|$)'
kc_scan "$1" "$retry_pattern" "" "$KC_CODE_PATHS" |
  KC_TEST=$KC_TEST_PATHS awk -F : '$1 !~ ENVIRON["KC_TEST"]'

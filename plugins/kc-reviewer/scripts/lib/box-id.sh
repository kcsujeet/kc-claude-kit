# shellcheck shell=bash
# What a checklist box id is. Sourced, never executed: shared by verify-topic-blocks.sh and build-review-report.sh,
# so a box id one of them accepts the other reads the same way.

# A box id without its §: letters, digits, then an optional lowercase letter (N4, SEC10, RL4a). A verdict may write
# it with or without the §, so a reader puts (§)? in front where the § is allowed. No backslash, so it passes to
# awk -v unchanged.
# shellcheck disable=SC2034  # read by the scripts that source this file
readonly BOX_ID_PATTERN='[A-Za-z]+[0-9]+[a-z]?'

#!/usr/bin/env bash
# Fails when a finding of a review is in none of the comments about to be posted, so rewording a comment cannot
# drop what it asked for.
#
# Usage: check-comments.sh <report> <comments.json>
#   <report>          the review's report: each finding is a line with its mark and its `path:line`
#   <comments.json>   the review as GitHub takes it: {"comments": [{"path": ..., "line": ..., "body": ...}]}
#
# Every finding needs a comment on its own line, or its place in the report's "Left out" part with the reason:
#   **Left out:** `src/orders/form.ts:12` the comment on line 8 asks for it too
# Prints one line per finding with neither and exits 1 when there is any, 0 when there is none, 2 on a usage error.
# Needs jq.
set -euo pipefail

usage() { echo "usage: check-comments.sh <report> <comments.json>" >&2; exit 2; }
[ "$#" -eq 2 ] || usage
[ -r "$1" ] || { echo "check-comments.sh: cannot read $1" >&2; exit 2; }
commented=$(jq -r '.comments[] | "\(.path):\(.line)"' "$2" 2>/dev/null) || { echo "check-comments.sh: $2 holds no comments" >&2; exit 2; }

COMMENTED=$commented perl -ne '
  BEGIN { %is_settled = map { $_ => 1 } split /\n/, $ENV{COMMENTED} }
  chomp;
  if (/^\*\*Left out:\*\*/) { $is_left_out = 1 } elsif (/^(?:\*\*|#|$)/) { $is_left_out = 0 }
  if ($is_left_out) { $is_settled{$1} = 1 while /`([^`]+:\d+)`:?\s+[^\s`]/g }
  elsif (/^[-*]\s+(?:\xF0\x9F\x94\xB4|\xF0\x9F\x9F\xA0|\xF0\x9F\x9F\xA1).*?`([^`]+:\d+)[^`]*`/) { push @places, $1 }
  END {
    my @missing = grep { !$is_settled{$_} } @places;
    print "$_ has no comment; write one on that line, or put it under \"Left out\" with the reason\n" for @missing;
    $? = @missing ? 1 : 0;
  }
' "$1"

#!/usr/bin/env bash
# Fails when a finding of a review is in none of the comments about to be posted, so rewording a comment cannot
# drop what it asked for.
#
# Usage: check-comments.sh <report> <comments.json>
#   <report>          the review's report: each finding is a line with its mark and its `path:line`
#   <comments.json>   the review as GitHub takes it: {"comments": [{"path": ..., "line": ..., "body": ...}]}
#
# Every finding needs a comment of its own that covers its line, or its place in the report's "Left out" part with
# the reason. That part ends at the next section or empty line:
#   **Left out:**
#   - `src/orders/form.ts:12` the comment on line 8 asks for it too
# Prints one line per finding with neither and exits 1 when there is any, 0 when there is none, 2 on a usage error.
# Needs jq.
set -euo pipefail

usage() { echo "usage: check-comments.sh <report> <comments.json>" >&2; exit 2; }
[ "$#" -eq 2 ] || usage
[ -r "$1" ] || { echo "check-comments.sh: cannot read $1" >&2; exit 2; }
# One line per comment that says something: first line, last line, path.
commented=$(jq -r '.comments[] | select((.body // "") | test("\\S")) | "\(.start_line // .line) \(.line) \(.path)"' "$2" 2>/dev/null) ||
  { echo "check-comments.sh: $2 holds no comments" >&2; exit 2; }

COMMENTED=$commented perl -ne '
  BEGIN { $section = ""; @comments = map { my ($first, $last, $path) = split / /, $_, 3; { first => $first, last => $last, path => $path } } split /\n/, $ENV{COMMENTED} }
  chomp;
  if (/^\*\*(Left out|Dropped):\*\*/) { $section = $1 } elsif (/^(?:\*\*|#|\s*$)/) { $section = "" }
  if ($section eq "Left out") { $is_left_out{$1} = 1 while /`([^`]+?:\d+)(?:-\d+)?`:?\s+[^\s`]/g }
  elsif ($section eq "" && /\xF0\x9F\x94\xB4|\xF0\x9F\x9F\xA0|\xF0\x9F\x9F\xA1/) {
    if (/`([^`]+?):(\d+)(?:-(\d+))?`/) { push @findings, { path => $1, first => $2, last => $3 // $2 } }
    else { print "a finding names no `path:line`: $_\n"; $problems++ }
  }
  END {
    if (!@findings && !$problems) { print "the report has no findings\n"; $problems++ }
    @findings = grep { !$is_left_out{"$_->{path}:$_->{first}"} } @findings;
    # A comment that ends on the same line belongs to that finding first; then one that overlaps it.
    for my $is_match (sub { $_[0]{last} == $_[1]{last} }, sub { $_[0]{first} <= $_[1]{last} && $_[1]{first} <= $_[0]{last} }) {
      my @open;
      for my $finding (@findings) {
        my ($comment) = grep { !$_->{is_used} && $_->{path} eq $finding->{path} && $is_match->($_, $finding) } @comments;
        if ($comment) { $comment->{is_used} = 1 } else { push @open, $finding }
      }
      @findings = @open;
    }
    for (@findings) { print "$_->{path}:$_->{first} has no comment of its own; write one, or give the reason in the report: **Left out:** `$_->{path}:$_->{first}` <reason>\n"; $problems++ }
    $? = $problems ? 1 : 0;
  }
' "$1"

#!/usr/bin/env bash
# Fails while a row of the try-out list has no answer, so a part of the change cannot be left out without a trace.
#
# Usage: check-tried.sh <file>
#   <file>   the list list-uses.sh wrote. Answers go under it, or in <file>.answers:
#              3 tried: the total updates after removing a line
#              5-9 tried: opened each, saved, read the row again
#              12 not tried: needs a card terminal
# One `tried` answer covers at most 10 rows, and no two say the same.
# Prints one line per problem, then `<n> tried, <m> not tried` and each reason a row was not tried, which the person is
# shown. Only when every row was tried does it record the try-out of the changed files for the list's commit and branch,
# so the pull request block lets the pull request through. Run it from the repo. Exits 0 then, 1 when not, 2 on a usage
# error.
set -euo pipefail

[ "$#" -eq 1 ] || { echo "usage: check-tried.sh <file>" >&2; exit 2; }
[ -r "$1" ] || { echo "check-tried.sh: cannot read $1" >&2; exit 2; }
plugin_root=$(cd "$(dirname "$0")/../../.." && pwd)

answers=()
[ ! -r "$1.answers" ] || answers=("$1.answers")
perl -e '
  use strict; use warnings;
  my ($list, $answers) = @ARGV;
  my $MAX_ROWS = 10; # more rows than this were not each looked at
  my (%row, %answer, %said, $problems);
  sub report_problem { print "$_[0]\n"; $problems++ }
  for my $path (grep { defined } $list, $answers) {
    open(my $file, "<", $path) or die "cannot read $path\n";
    while (my $line = <$file>) {
      chomp $line;
      if ($path eq $list && $line =~ /^\[(\d+)\] (.*)/) { $row{$1} = $2; next }
      next if $line =~ /^\s*$/ || $path eq $list && $line =~ /^head /;
      my ($numbers, $kind, $text) = $line =~ /^\s*(\d+(?:[\s,-]+\d+)*)\s+(tried|not tried):\s*(.*?)\s*$/;
      if (!defined $numbers) { report_problem("cannot read \"$line\"; write \"3 tried: <what was seen>\" or \"3 not tried: <reason>\""); next }
      if ($text eq "") { report_problem("\"$line\" says nothing; write what was seen, or why it was not tried"); next }
      my @rows = map { my ($first, $last) = split /-/; $first .. $last // $first } split /[,\s]+/, $numbers;
      $answer{$_} = [$kind, $text] for @rows;
      next unless $kind eq "tried";
      report_problem("\"$line\" answers " . @rows . " rows; one answer covers at most $MAX_ROWS, so say what was seen in each part") if @rows > $MAX_ROWS;
      report_problem("\"$text\" answers two lines; say what was seen for each") if $said{$text}++;
    }
  }
  for my $number (sort { $a <=> $b } keys %answer) { report_problem("there is no row $number") unless exists $row{$number} }
  my ($tried, @skipped) = (0);
  for my $number (sort { $a <=> $b } keys %row) {
    if (!$answer{$number}) { report_problem("row $number has no answer: $row{$number}") }
    elsif ($answer{$number}[0] eq "tried") { $tried++ }
    else { push @skipped, "not tried: $number $row{$number}: $answer{$number}[1]" }
  }
  print "$tried tried, ", scalar @skipped, " not tried\n";
  print "$_\n" for @skipped;
  print "nothing is recorded: try those rows, or show the person the list of them and, on their word, open the pull request with KC_STEPS_SKIPPED=\"<their reason>\" in front\n" if @skipped;
  exit($problems || @skipped ? 1 : 0);
' "$1" ${answers[@]+"${answers[@]}"}

head_line=$(grep -m 1 '^head ' "$1") || { echo "check-tried.sh: $1 names no commit; make it with list-uses.sh" >&2; exit 1; }
IFS=$'\t' read -r sha branch <<< "${head_line#head }"
sed -nE 's/^\[[0-9]+\] ([^ ].*)/\1/p' "$1" | bash "$plugin_root/scripts/record-step.sh" tried . "$sha" "$branch"

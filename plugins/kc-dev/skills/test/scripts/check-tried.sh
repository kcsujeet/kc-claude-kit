#!/usr/bin/env bash
# Fails while a row of the try-out list has no answer, so a part of the change cannot be left out without a trace.
#
# Usage: check-tried.sh <file>
#   <file>   the list list-uses.sh wrote. Answers go under it, or in <file>.answers:
#              3 tried: the total updates after removing a line
#              5-9 tried: opened each, saved, read the row again
#              12 not tried: needs a card terminal
# One `tried` answer covers at most 10 rows, and no two say the same. A row that says to compare two versions
# is tried with one of:
#   4 tried: /tmp/compare/report.txt        what compare-versions.mjs wrote for this commit, with each difference explained
#   4 tried: gave both: <input>, <result>   only when neither file is a screen's
#   4 tried: not a version of it: <reason>  when the names are alike by chance
# The rounds of trying stand in <file>.answers, which a new list leaves alone, each done another way, until one finds nothing:
#   round 1: 3 found: walked each screen by hand
#   round 2: 0 found: 2,000 random keys and clicks
# A list with a row to compare two versions also names the report people read, and the way back when it goes wrong:
#   report: <link>                          or `report: in the pull request: <why a table is enough>`
#   way back: <the switch that turns it off, or how the pull request is taken back and why it needs no switch>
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
  my $head = "";
  my (@rounds, $report_link, $way_back);
  sub report_problem { print "$_[0]\n"; $problems++ }
  for my $path (grep { defined } $list, $answers) {
    open(my $file, "<", $path) or die "cannot read $path\n";
    while (my $line = <$file>) {
      chomp $line;
      if ($path eq $list && $line =~ /^\[(\d+)\] (.*)/) { $row{$1} = $2; next }
      if ($path eq $list && $line =~ /^head (\w+)/) { $head = $1; next }
      next if $line =~ /^\s*$/;
      if ($line =~ /^\s*(?:-\s*)?round (\d+): *(\d+) found:\s*(.*?)[\s.;!]*$/i) {
        my ($number, $found, $how) = ($1, $2, $3);
        report_problem("round $number says nothing of how it was done") if $how eq "";
        report_problem("round $number comes after " . (@rounds ? "round $rounds[-1][0]" : "no other") . "; number them in turn") if $number != @rounds + 1;
        report_problem("round $number was done as another round was: \"$how\"; look in a different way") if $how ne "" && grep { lc $_->[2] eq lc $how } @rounds;
        push @rounds, [$number, $found, $how];
        next;
      }
      if ($line =~ /^\s*(?:-\s*)?round/i) { report_problem("cannot read \"$line\"; write \"round 1: 3 found: <how you looked>\", with a number"); next }
      if ($line =~ /^\s*(?:-\s*)?way back:\s*(.*?)\s*$/i) { $way_back = $1; next }
      if ($line =~ /^\s*(?:-\s*)?report:\s*(.*?)\s*$/i) { $report_link = $1; next }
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
  # Each report an answer names. A path may hold spaces, so it starts at the first place that makes a file.
  sub find_reports {
    my ($said) = @_;
    my @reports;
    while ($said =~ /(.*?report\.txt)/g) {
      my $piece = $1;
      my ($report) = grep { -f $_ } map { substr($piece, $_) } grep { $_ == 0 || substr($piece, $_ - 1, 1) =~ /[\s,:(`"\x27]/ } 0 .. length($piece) - 1;
      if (defined $report) { push @reports, $report; next }
      my ($path) = $piece =~ /(\S*)$/;
      report_problem("no such report: $path") if $path =~ m{/};
    }
    return @reports;
  }
  # A difference is explained under the report, or in <report>.answers, as "D3 ok: <reason>".
  sub check_comparison {
    my ($number, $said) = @_;
    return if $said =~ /^not a version of it: *\S/;
    return if $said =~ /^gave both: *\S/ && $row{$number} !~ /\.(?:[jt]sx|vue|svelte|html?|erb|haml|slim|s?css)$/;
    my @reports = find_reports($said);
    if (!@reports) { report_problem("row $number compares two versions: name the report.txt that compare-versions.mjs wrote"); return }
    for my $report (@reports) {
      my (%difference, %is_explained, $watched, $commit);
      for my $path (grep { -f $_ } $report, "$report.answers") {
        open(my $file, "<", $path) or die "cannot read $path\n";
        while (<$file>) {
          if (/^compared \d+ flows.* (\d+) elements watched/) { $watched = $1 }
          elsif (/^commit (\w+), old /) { $commit = $1 }
          elsif (/^D(\d+) ok:\s*\S/) { $is_explained{$1} = 1 }
          elsif (/^D(\d+) (.*)/) { $difference{$1} = $2 }
        }
      }
      if (!defined $watched || !defined $commit) { report_problem("$report is not a report of compare-versions.mjs"); next }
      report_problem("$report watched nothing") unless $watched;
      report_problem("$report is of commit $commit, not of the list\x27s: compare again") if $commit ne $head;
      for (sort { $a <=> $b } keys %difference) { report_problem("row $number: D$_ is not explained: " . substr($difference{$_}, 0, 200)) unless $is_explained{$_} }
    }
  }
  for my $number (sort { $a <=> $b } keys %answer) {
    check_comparison($number, $answer{$number}[1]) if ($row{$number} // "") =~ /^\s+compare with/ && $answer{$number}[0] eq "tried";
  }
  for my $number (sort { $a <=> $b } keys %answer) { report_problem("there is no row $number") unless exists $row{$number} }
  if (%row && !@rounds) { report_problem("no round is written down; add \"round 1: <n> found: <how you looked>\"") }
  if (@rounds && $rounds[-1][1] > 0) { report_problem("round $rounds[-1][0] found $rounds[-1][1]; go again in a different way, until a round finds nothing") }
  if (grep { $row{$_} =~ /^\s+compare with/ && ($answer{$_}[1] // "") !~ /^not a version of it:/ } keys %row) {
    report_problem("a part replaces another: add \"report: <link>\", or \"report: in the pull request: <why a table is enough>\"") unless ($report_link // "") =~ m{^https?://\S+|^in the pull request: *\S};
    report_problem("a part replaces another: add \"way back: <the switch that turns it off, or how it is taken back and why it needs none>\"") unless ($way_back // "") =~ /\w/;
  }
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

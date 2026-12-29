#!/usr/bin/env bash
# Fails when a review leaves a scan hit unanswered, or a reviewer's finding out of the report, so neither can be
# dropped without a trace.
#
# Usage: check-answers.sh <dir> [<report>]
#   <dir>      the folder gather.sh made. Beside its scans.txt, where each hit has a number, the reviewers save:
#              answers-<job>.txt    one line for each hit, or for several hits of one scan with one reason:
#                                     12 finding src/orders/refund.ts:42
#                                     13,15-18 fine: import paths, not copied values
#              findings-<job>.md    their findings, each a line with its mark and its `path:line`
#   <report>   the report as it will be shown; without it only the answers are checked
#
# Every hit needs an answer. Every place in a findings file, and every place a `finding` answer names, must be
# in the report, among the findings or under "Dropped" with the reason.
# Prints one line per problem and exits 1 when there is any, 0 when there is none, 2 on a usage error.
set -euo pipefail

usage() { echo "usage: check-answers.sh <dir> [<report>]" >&2; exit 2; }
{ [ "$#" -ge 1 ] && [ "$#" -le 2 ]; } || usage
[ -r "$1/scans.txt" ] || { echo "check-answers.sh: no scans.txt in $1" >&2; exit 2; }
[ "$#" -eq 1 ] || [ -r "$2" ] || { echo "check-answers.sh: cannot read $2" >&2; exit 2; }

perl -e '
  use strict; use warnings;
  my ($dir, $report_path) = @ARGV;
  my $problems = 0;
  sub report_problem { print "$_[0]\n"; $problems++ }
  sub read_lines { my ($path) = @_; open(my $file, "<", $path) or die "cannot read $path\n"; chomp(my @lines = <$file>); return @lines }
  sub list_files { my ($pattern) = @_; opendir(my $folder, $dir) or die "cannot read $dir\n"; return map { "$dir/$_" } sort grep { /$pattern/ } readdir $folder }

  my (%scan_of, %text_of, $scan);
  for my $line (read_lines("$dir/scans.txt")) {
    if ($line =~ /^## (\S+)/) { $scan = $1 }
    elsif ($line =~ /^\[(\d+)\] (.*)/) { $scan_of{$1} = $scan; $text_of{$1} = $2 }
  }

  my (%is_answered, %source_of);
  for my $path (list_files(qr/^answers-.*\.txt$/)) {
    (my $name = $path) =~ s{.*/}{};
    for my $line (read_lines($path)) {
      next if $line =~ /^\s*$/;
      my ($numbers, $place, $reason) = $line =~ /^\s*(\d[\d,\s-]*?)\s+(?:finding\s+`?([^\s`]+:\d+)`?|fine:\s*(\S.*))\s*$/;
      if (!defined $numbers) { report_problem("$name: cannot read \"$line\"; write \"12 finding <path>:<line>\" or \"12 fine: <reason>\""); next }
      my %scans;
      for my $part (split /[,\s]+/, $numbers) {
        my ($first, $last) = split /-/, $part;
        for my $number ($first .. $last // $first) {
          if (!exists $text_of{$number}) { report_problem("$name: there is no hit $number"); next }
          $scans{ $scan_of{$number} } = 1;
          $is_answered{$number} = 1;
        }
      }
      report_problem("$name: \"$line\" gives hits of " . keys(%scans) . " scans one answer; answer each scan on its own") if keys %scans > 1;
      $source_of{$place} //= $name if defined $place;
    }
  }
  for my $number (sort { $a <=> $b } keys %text_of) {
    report_problem("hit $number has no answer: $scan_of{$number}: $text_of{$number}") unless $is_answered{$number};
  }

  for my $path (list_files(qr/^findings-.*\.md$/)) {
    (my $name = $path) =~ s{.*/}{};
    for my $line (read_lines($path)) {
      next unless $line =~ /^\s*[-*]\s+(?:\xF0\x9F\x94\xB4|\xF0\x9F\x9F\xA0|\xF0\x9F\x9F\xA1)/;
      if ($line =~ /`([^`\s]+:\d+)[^`]*`/) { $source_of{$1} //= $name }
      else { report_problem("$name: a finding names no `path:line`: $line") }
    }
  }
  if (defined $report_path) {
    my $report = join "\n", read_lines($report_path);
    for my $place (sort keys %source_of) {
      # The report writes paths from the repo root; a reviewer may have written the full one of the checkout.
      (my $repo_path = $place) =~ s{^\Q$dir\E/(?:checkout/)?}{};
      report_problem("$source_of{$place}: $repo_path is not in the report; add it as a finding, or under Dropped with the reason") unless $report =~ /(?<![\w.\/-])\Q$repo_path\E(?!\d)/;
    }
  }
  exit($problems ? 1 : 0);
' "$@"

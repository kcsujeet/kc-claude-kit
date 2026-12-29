#!/usr/bin/env bash
# Fails when a review leaves a scan hit unanswered, a reviewer's finding out of the report, or another place with
# the same problem unmentioned, so none can be dropped without a trace.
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
#
# Every finding in the report also says what to search for to find its cause elsewhere, on a line under it:
#     Same: `isDirty`                        an extended regex, searched in the changed files
#     Same: `isDirty` in `src/orders`        or in these files and folders (more than one: `a`, `b`)
#     Same: none: a missing test             nothing to search for, with the reason
# This script runs the search in <dir>/checkout, else in the current repo. Each line it finds must be in the
# report as `path:line` (or `path:4,9-12`): in the finding, or named as fine with the reason. The search has to
# find something in the finding's own file, or it is the wrong search, and at most MAX_MATCHES lines.
# Prints one line per problem and exits 1 when there is any, 0 when there is none, 2 on a usage error.
set -euo pipefail

usage() { echo "usage: check-answers.sh <dir> [<report>]" >&2; exit 2; }
{ [ "$#" -ge 1 ] && [ "$#" -le 2 ]; } || usage
[ -r "$1/scans.txt" ] || { echo "check-answers.sh: no scans.txt in $1" >&2; exit 2; }
[ "$#" -eq 1 ] || [ -r "$2" ] || { echo "check-answers.sh: cannot read $2" >&2; exit 2; }

export MAX_MATCHES=20
repo_root=$1/checkout
[ -d "$repo_root" ] || repo_root=$(git rev-parse --show-toplevel 2>/dev/null || true)

REPO_ROOT=$repo_root perl -e '
  use strict; use warnings;
  my ($dir, $report_path) = @ARGV;
  my ($repo_root, $max_matches) = @ENV{qw(REPO_ROOT MAX_MATCHES)};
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
  # Prints a problem, or returns the places (`path:line`) where the search finds the pattern.
  sub search_repo {
    my ($place, $pattern, @paths) = @_;
    if ($repo_root eq "") { report_problem("$place: cannot search outside a git repo; run this in the repo under review"); return }
    # A folder name may hold brackets, so only a path with a star is read as a pattern.
    my @scopes = map { (/\*/ ? ":(top,glob)" : ":(top,literal)") . $_ } @paths;
    open(my $matches, "-|", "git", "-C", $repo_root, "grep", "--untracked", "-IznE", "-e", $pattern, "--", @scopes) or die "cannot run git\n";
    my @places = map { my ($path, $line) = split /\0/; "$path:$line" } <$matches>;
    close $matches;
    if ($? >> 8 > 1) { report_problem("$place: git cannot search for `$pattern`"); return }
    (my $own_path = $place) =~ s/:\d+$//;
    if (!grep { /^\Q$own_path\E:/ } @places) { report_problem("$place: `$pattern` is not in $own_path, so it does not find this problem; search for its cause"); return }
    if (@places > $max_matches) { report_problem("$place: `$pattern` is on " . @places . " lines; make it more exact, or name the folders after \"in\""); return }
    return @places;
  }

  if (defined $report_path) {
    my @report = read_lines($report_path);
    my %is_named;
    for my $line (@report) {
      while ($line =~ /`([^`]+?):(\d+(?:[,-]\d+)*)`/g) {
        my ($path, $numbers) = ($1, $2);
        for my $part (split /,/, $numbers) {
          my ($first, $last) = split /-/, $part;
          $is_named{"$path:$_"} = 1 for $first .. $last // $first;
        }
      }
    }
    for my $place (sort keys %source_of) {
      # The report writes paths from the repo root; a reviewer may have written the full one of the checkout.
      (my $repo_path = $place) =~ s{^\Q$dir\E/(?:checkout/)?}{};
      report_problem("$source_of{$place}: $repo_path is not in the report; add it as a finding, or under Dropped with the reason") unless $is_named{$repo_path};
    }

    # Each finding with the lines under it, up to the next finding or section.
    my (@findings, $is_in_finding);
    for my $line (@report) {
      if ($line =~ /^[-*]\s+(?:\xF0\x9F\x94\xB4|\xF0\x9F\x9F\xA0|\xF0\x9F\x9F\xA1).*?`([^`]+:\d+)[^`]*`/) { push @findings, { place => $1, text => $line }; $is_in_finding = 1 }
      elsif ($line =~ /^(?:[-*#]|$)/) { $is_in_finding = 0 }
      elsif ($is_in_finding) { $findings[-1]{text} .= "\n$line" }
    }
    for my $finding (@findings) {
      my $place = $finding->{place};
      next if $finding->{text} =~ /\bSame: none: *\S/;
      my ($pattern, $scope) = $finding->{text} =~ /\bSame: `([^`]+)`(?: in ((?:`[^`]+`(?:, )?)+))?/;
      if (!defined $pattern) { report_problem("$place: say what to search for to find the same problem elsewhere: \"Same: `<regex>`\", or \"Same: none: <reason>\""); next }
      my @paths = defined $scope ? $scope =~ /`([^`]+)`/g : -r "$dir/files.txt" ? read_lines("$dir/files.txt") : ();
      for my $match (search_repo($place, $pattern, @paths)) {
        report_problem("$place: `$pattern` is also at $match; add it to the finding, or say why it is fine there") unless $is_named{$match};
      }
    }
  }
  exit($problems ? 1 : 0);
' "$@"

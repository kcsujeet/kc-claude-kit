#!/usr/bin/env bash
# changed-code-files.sh [--deleted] <from> [<to>], or --paths < paths: the code files a change touches, one per line, from the repo's root.
# Without <to> the change runs to the working tree, new files included. Tests, stories, config files and files that
# declare only types are left out. So are deleted files, which have nothing to try; --deleted keeps them for a review.
# With --paths, the paths read from stdin that count as code, whatever they declare now.
# The try-out list and the pull request block share it. One process reads every file, so a large change stays fast.
# Exits 1 when git cannot compare, 2 on a usage error.
set -euo pipefail

usage() { echo "usage: changed-code-files.sh [--deleted] <from> [<to>] | --paths" >&2; exit 2; }
script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../skills/review/scripts/lib/diff-lines.sh
. "$script_dir/../skills/review/scripts/lib/diff-lines.sh"

filter=--diff-filter=d
paths=
if [ "${1:-}" = --deleted ]; then filter=; shift; fi
if [ "${1:-}" = --paths ]; then paths=1; shift; [ "$#" -eq 0 ] || usage
else { [ "$#" -ge 1 ] && [ "$#" -le 2 ]; } || usage; fi
cd "$(git rev-parse --show-toplevel)"

# Templates, styles and tasks are code here too; the scans read fewer.
KC_CODE="$KC_CODE_PATHS|\.(vue|svelte|rake|erb|jbuilder|arb|haml|slim|css|scss)$" \
KC_PATHS_ONLY=$paths KC_LEFT_OUT="$KC_TEST_PATHS|\.stories\.|(\.config\.[A-Za-z]+$|(^|/)\.[^/]+(/|$)|\.d\.[cm]?ts$)" \
  perl -MIPC::Open2 -e '
  use strict; use warnings;
  my ($filter, $from, $to) = @ARGV;
  my $RUNS = qr/^[ \t]*(?:export[ \t]+)?(?:default[ \t]+)?(?:declare[ \t]+)?(?:abstract[ \t]+)?(?:async[ \t]+)?(?:const|let|var|function|class|enum)\b|^[ \t]*export[ \t]+default[ \t]+(?!interface\b|type\b)/m;
  my $TYPES = qr/^[ \t]*(?:export[ \t]+)?(?:default[ \t]+)?(?:declare[ \t]+)?(?:type|interface)[ \t]+[A-Za-z_\$]/m;
  sub list_paths {
    open(my $git, "-|", "git", @_) or exit 1;
    local $/ = "\0";
    chomp(my @paths = <$git>);
    close $git or exit 1;
    return @paths;
  }
  my %changed;
  if ($ENV{KC_PATHS_ONLY}) { chomp(my @given = <STDIN>); %changed = map { $_ => 1 } @given }
  else { %changed = map { $_ => 1 } list_paths("diff", "--name-only", "-z", "-M", $filter || (), $from, $to || (), "--") }
  if (!$to && !$ENV{KC_PATHS_ONLY}) { $changed{$_} = 1 for list_paths("ls-files", "-z", "--others", "--exclude-standard") }

  my ($reader, $in, $out);
  sub read_blob {
    $reader //= open2($out, $in, "git", "cat-file", "--batch");
    print {$in} "$_[0]\n";
    my $header = <$out> // return;
    my ($size) = $header =~ / blob (\d+)$/ or return;
    read($out, my $text, $size + 1);
    return $text;
  }
  sub get_text {
    my ($path) = @_;
    return read_blob("$to:$path") // read_blob("$from:$path") // "" if $to;
    open(my $file, "<", $path) or return read_blob("$from:$path") // "";
    local $/;
    return <$file> // "";
  }

  for my $path (sort keys %changed) {
    next unless $path =~ /$ENV{KC_CODE}/ && $path !~ /$ENV{KC_LEFT_OUT}/;
    if (!$ENV{KC_PATHS_ONLY} && $path =~ /\.[cm]?tsx?$/) {
      my $text = get_text($path);
      next if $text =~ $TYPES && $text !~ $RUNS;
    }
    print "$path\n";
  }
  ' -- "$filter" "${1:-}" "${2:-}"

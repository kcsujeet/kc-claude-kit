#!/usr/bin/env bash
# A ternary written over several lines: a formatter left its `?` or `:` at the start or end of a line. Use a named
# value, an `if` or a lookup.
#
# Usage: multi-line-ternaries.sh <diff-file|-> [repo-root]
# Scans the added lines of code files. A conditional type (after `extends`) is no ternary; object keys, `case x:`,
# `?.`, `??` and optional members never match. ternaries.sh leaves these lines to this scan.
# Prints `path:line: text` per hit. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"

# The unchanged lines around an added one tell a conditional type apart.
kc_shown_lines "$1" | KC_CODE="$KC_CODE_PATHS|\.(vue|svelte)$" perl -ne '
  chomp;
  my ($path, $line, $mark, $text) = split /\t/, $_, 4;
  next unless $path =~ $ENV{KC_CODE} && $path !~ /\.(?:sh|bash|py)$/;
  if (($last_path // "") ne $path) { ($last_path, $previous) = ($path, ""); %in_type = () }
  next if $text =~ /^\s*(?:\/\/|\*|\/\*|#|$)/;
  my ($indent) = $text =~ /^(\s*)/;
  my $starts = $text =~ /^\s*(?:\?(?![.?])|:(?=\s))/;
  my $ends = $text =~ /\s[?:]\s*$/;
  # A conditional type: the line after an extends, its own "extends ... ?", or the ":" of one already open.
  my $follows_extends = $previous =~ /\bextends\b/ && ($starts || $ends);
  my $opens_one = $text =~ /\bextends\b.*\?\s*$/;
  my $closes_one = $starts && $text =~ /^\s*:/ && $in_type{ length $indent };
  my $is_type = $follows_extends || $opens_one || $closes_one;
  $in_type{ length $indent } = 1 if $is_type && $text =~ /^\s*\?/;
  delete $in_type{ length $indent } if $text =~ /^\s*:/;
  print "$path:$line: $text\n" if $mark eq "+" && !$is_type && ($starts || $ends);
  $previous = $text;
'

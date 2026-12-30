#!/usr/bin/env bash
# Checks text a person will read against the write-for-humans rules a script can decide, so a pull request
# description, message, note or set of review comments is fixed before anyone sees it.
#
# Usage: check-writing.sh [--comments] <text-file>...
#   <text-file>     one text per file; several files are a set, read side by side
#   --comments      the texts are review comments, one short paragraph each: the paragraph rule is skipped, and a first
#                   line that is only a label (**issue**, **question**) is set aside
#
# Each text (code blocks, inline code and link targets set aside) must have:
#   - no sentence over 25 words;
#   - at most 2 sentences in a paragraph, so the problem, the cause and the fix each stand alone; a
#     bullet is its own paragraph;
#   - none of the step words that say how the code does a thing, not what happens: enqueue, dequeue,
#     instantiate, invoke;
#   - with --comments, no name for a piece of code syntax where plain words do ("early return", "ternary",
#     "spread", "memoize", "undefined"), outside inline code;
#   - with --comments, no pointer the reader has to look up ("in both places", "the former", "respectively");
#   - no "close", "fix" or "resolve" said with a "not" before a ticket or issue number ("does not close ABC-1"):
#     a tracker reads the word and the number, ignores the "not", and links the merge to close it;
#   - no sweeping claim ("nothing was lost", "no tests were dropped", "works everywhere") in a paragraph with
#     neither a number nor a link that backs it.
# A set of texts (two or more, each of two or more sentences) must not have two that open with the same
# two words, or two whose last sentence starts with the same two words (a run of "Could we ...?"); the
# later one is named. A one-sentence text ("Fixed in <sha>.") is left out of that.
#
# Prints one line per problem and exits 1 when there is any, 0 when every text passes, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
usage() { echo "usage: $script_name [--comments] <text-file>..." >&2; exit 2; }

comments=0
if [ "${1:-}" = --comments ]; then comments=1; shift; fi
[ "$#" -ge 1 ] || usage
for input in "$@"; do
  [ -r "$input" ] || { echo "$script_name: cannot read $input" >&2; exit 2; }
done

KC_COMMENTS=$comments perl -CSA -e '
  use strict; use warnings;
  my $max_words = 25;
  my $max_sentences = 2;
  my $step_words = qr/\b(enqueue[ds]?|enqueuing|dequeue[ds]?|dequeuing|instantiat(?:e|es|ed|ing)|invok(?:e|es|ed|ing))\b/i;
  my %plain_words_for = (
    "early return" => "a simple `if`", "ternary" => "`? :`", "ternaries" => "`? :`", "undefined" => "empty, or not set",
    "conditional spread" => "say what the line does", "spreads" => "adds the fields", "memoize" => "remember", "memoizes" => "remembers", "memoized" => "remembered",
    "memoization" => "remembering", "nullish" => "empty", "coerce" => "turn into", "coerces" => "turns into", "coerced" => "turned into",
  );
  my $code_jargon = join "|", map { s/ /\\s+/r } sort { length $b <=> length $a } keys %plain_words_for;
  my $lost_pointer = qr/\b(in both places|in both spots|the former|the latter|respectively|the aforementioned)\b/i;
  my $sweeping_claim = qr/\b(nothing (?:else )?(?:(?:was|is|has been|got) )?(?:lost|changed|broken|broke|dropped|removed|missed)|no (?:\w+ )?(?:checks?|tests?|data|behaviou?r|features?) (?:(?:was|were|is|are|has been|have been|got) )?(?:lost|changed|broken|dropped|removed)|works? everywhere|(?:fully|completely) (?:safe|tested|covered))\b/i;
  # A tracker key is in capitals; UTF-8, SHA-256 and ISO-8601 only look like one.
  my $not = qr/\b(?:not|never|without|cannot|\w+n[\x27\x{2019}]t)\s+(?:(?:yet|actually|fully|quite)\s+)?/i;
  my $closing_word = qr/(?:clos(?:e[sd]?|ing)|fix(?:es|ed|ing)?|resolv(?:e[sd]?|ing))\b:?\s*\[?/i;
  my $ticket = qr/(?:(?!(?:UTF|SHA|ISO)-)[A-Z][A-Z0-9]*-\d+|(?:[\w.\/-]+)?#\d+|https?:\/\/\S+\/issues?\/[\w-]+)/;
  my $negated_close = qr/(\b$not$closing_word$ticket)/;
  my $proof_mark = "\x{1}";
  my @texts;
  for my $path (@ARGV) {
    local $/; open(my $fh, "<:encoding(UTF-8)", $path) or exit 2;
    push @texts, [$path, scalar <$fh>];
  }
  my $problems = 0;
  sub report { my ($where, $what) = @_; $what =~ s/$proof_mark//g; print "$where: $what\n"; $problems++ }
  sub sentences_of { my ($paragraph) = @_; return grep { /\w/ } split /(?<=[.!?])\s+/, $paragraph }
  sub two_words { my ($sentence) = @_; my @words = map { lc } $sentence =~ /[[:alnum:]\x27]+/g; return join " ", grep { defined } @words[0 .. 1] }
  my (%opener, %closing);
  for my $entry (@texts) {
    my ($where, $text) = @$entry;
    $text =~ s/```.*?```//gs;
    (my $spoken = $text) =~ s/`[^`\n]*`//g;
    report($where, "\"$1\" still links the number, so merging can close it; say it without close, fix or resolve") if $spoken =~ $negated_close;
    if ($ENV{KC_COMMENTS}) {
      if ($spoken =~ /\b($code_jargon)\b/i) {
        my $word = $1;
        (my $key = lc $word) =~ s/\s+/ /g;
        report($where, "uses the code word \"$word\"; say it plainly ($plain_words_for{$key})");
      }
      report($where, "points with \"$1\"; name the thing or the place instead") if $spoken =~ $lost_pointer;
    }
    $text =~ s/`([^`\n]*)`/($1 =~ m{\d} ? $proof_mark : "") . "code"/ge;
    $text =~ s/\[([^\]\n]*)\]\([^)\s]*\)/$proof_mark$1/g;
    $text =~ s{https?://\S+}{${proof_mark}link}g;
    $text =~ s/\b(e)\.(g)\./$1$2/gi;
    $text =~ s/\b(i)\.(e)\./$1$2/gi;
    $text =~ s/^\s*\*\*(?:issue|suggestion|question|nitpick|praise)\*\*:?[ \t]*\n// if $ENV{KC_COMMENTS};
    my @paragraphs;
    my $current = "";
    for my $line (split /\n/, $text) {
      if ($line =~ /^\s*$/ || $line =~ /^\s*(#|\||>)/) { push @paragraphs, $current if $current ne ""; $current = ""; next }
      if ($line =~ /^\s*(?:[-*+]|\d+[.)])\s+(.*)$/) { push @paragraphs, $current if $current ne ""; $current = ""; push @paragraphs, $1; next }
      $current = $current eq "" ? $line : "$current $line";
    }
    push @paragraphs, $current if $current ne "";
    my @all;
    for my $paragraph (@paragraphs) {
      my @sentences = sentences_of($paragraph);
      push @all, @sentences;
      for my $sentence ($paragraph =~ /\d|$proof_mark/ ? () : @sentences) {
        # "It does not work everywhere" says what is missing, so it claims nothing.
        # A quoted claim is an example, not one the text makes.
        (my $own_words = $sentence) =~ s/"[^"]*"//g;
        next if $own_words !~ $sweeping_claim || substr($own_words, 0, $-[0]) =~ /\b(?:not|never|cannot)\b|n\x27t\b/i;
        $own_words =~ $sweeping_claim;
        report($where, "claims \"$1\" with nothing to back it; say how it was checked, with a number or a link, or what was not checked");
      }
      if (!$ENV{KC_COMMENTS} && @sentences > $max_sentences) {
        report($where, sprintf("has a paragraph of %d sentences (\"%s...\"); keep to %d, with the problem, the cause and the fix each in its own paragraph", scalar @sentences, join(" ", (split " ", $paragraph)[0 .. 3]), $max_sentences));
      }
    }
    for my $sentence (@all) {
      my $words = () = $sentence =~ /\S+/g;
      next unless $words > $max_words;
      report($where, sprintf("has a %d-word sentence (\"%s...\"); split it, one idea each", $words, join(" ", (split " ", $sentence)[0 .. 5])));
    }
    if ($text =~ $step_words) {
      report($where, "uses the step word \"$1\"; say what happens in everyday words (\"starts after the payment finishes\")");
    }
    next unless @all >= 2;
    push @{ $opener{ two_words($all[0]) } }, $where;
    push @{ $closing{ two_words($all[-1]) } }, $where;
  }
  for my $key (sort keys %opener) {
    my ($first, @later) = @{ $opener{$key} };
    report($_, "opens the same way as $first (\"$key ...\"); reword one") for @later;
  }
  for my $key (sort keys %closing) {
    my ($first, @later) = @{ $closing{$key} };
    report($_, "ends the same way as $first (\"$key ...\"); reword one") for @later;
  }
  exit($problems ? 1 : 0);
' "$@"

#!/usr/bin/env bash
# Checks text a person will read against kc-handbook:write-for-humans, the rules a script can decide,
# so a PR description, message, note or set of review comments is fixed before anyone sees it.
#
# Usage: check-writing.sh [--comments] <text-file>...
#        check-writing.sh --drafts <drafts.json>
#   <text-file>     one text per file; several files are a set, read side by side
#   --drafts        the JSON array of {body, ...} that kc-reviewer's build-comment-payloads.sh takes; each
#                   body is one text, read without its label line and its code blocks
#   --comments      the texts are review comments, one short paragraph each: the paragraph rule is skipped
#                   (check-draft-format.sh holds a comment's length); --drafts implies it
#
# Each text (code blocks, inline code and link targets set aside) must have:
#   - no sentence over 25 words (§WH2);
#   - at most 2 sentences in a paragraph, so the problem, the cause and the fix each stand alone; a
#     bullet is its own paragraph (§WH6);
#   - none of the step words that say how the code does a thing, not what happens: enqueue, dequeue,
#     instantiate, invoke (§WH4).
# A set of texts (two or more, each of two or more sentences) must not have two that open with the same
# two words, or two whose last sentence starts with the same two words (a run of "Could we ...?"); the
# later one is named (§WH7). A one-sentence text ("Fixed in <sha>.") is left out of that.
#
# Prints one line per problem and exits 1 when there is any, 0 when every text passes, 2 on a usage error.
set -euo pipefail

script_name=$(basename "$0")
usage() { echo "usage: $script_name [--comments] <text-file>... | $script_name --drafts <drafts.json>" >&2; exit 2; }

mode=files
comments=0
case "${1:-}" in
  --drafts) mode=drafts; comments=1; shift; [ "$#" -eq 1 ] || usage ;;
  --comments) comments=1; shift ;;
esac
[ "$#" -ge 1 ] || usage
for input in "$@"; do
  [ -r "$input" ] || { echo "$script_name: cannot read $input" >&2; exit 2; }
done

KC_MODE=$mode KC_COMMENTS=$comments perl -MJSON::PP -CSA -e '
  use strict; use warnings;
  my $max_words = 25;
  my $max_sentences = 2;
  my $step_words = qr/\b(enqueue[ds]?|enqueuing|dequeue[ds]?|dequeuing|instantiat(?:e|es|ed|ing)|invok(?:e|es|ed|ing))\b/i;
  my @texts;
  if ($ENV{KC_MODE} eq "drafts") {
    local $/; open(my $fh, "<:encoding(UTF-8)", $ARGV[0]) or exit 2;
    my $drafts = eval { JSON::PP->new->decode(<$fh>) };
    if (ref $drafts ne "ARRAY") { print STDERR "drafts file is not a JSON array\n"; exit 2 }
    my $number = 0;
    for my $draft (@$drafts) {
      $number++;
      my $body = $draft->{body} // "";
      next unless !ref $body && $body =~ /\S/;
      $body =~ s/\A[^\n]*\n//;  # the label line
      push @texts, ["draft $number", $body];
    }
  } else {
    for my $path (@ARGV) {
      local $/; open(my $fh, "<:encoding(UTF-8)", $path) or exit 2;
      push @texts, [$path, scalar <$fh>];
    }
  }
  my $problems = 0;
  sub report { my ($where, $what) = @_; print "$where: $what\n"; $problems++ }
  sub sentences_of { my ($paragraph) = @_; return grep { /\w/ } split /(?<=[.!?])\s+/, $paragraph }
  sub two_words { my ($sentence) = @_; my @words = map { lc } $sentence =~ /[[:alnum:]\x27]+/g; return join " ", grep { defined } @words[0 .. 1] }
  my (%opener, %closing);
  for my $entry (@texts) {
    my ($where, $text) = @$entry;
    $text =~ s/```.*?```//gs;
    $text =~ s/`[^`\n]*`/code/g;
    $text =~ s/\[([^\]\n]*)\]\([^)\s]*\)/$1/g;
    $text =~ s{https?://\S+}{link}g;
    $text =~ s/\b(e)\.(g)\./$1$2/gi;
    $text =~ s/\b(i)\.(e)\./$1$2/gi;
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

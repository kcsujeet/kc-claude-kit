#!/usr/bin/env perl
# read-commands.pl <folder> < command text: the merges, posts, texts and pushes a shell command would do, one per line,
# for guard-commands.sh. It reads quotes, comments, heredocs, $(...) and leading words (if, !, env, timeout 60) the way
# a shell does, so what a command only mentions is not listed. Fields are cut by \x1f:
#   merge <approved>
#   post  <approved> <folder> <repo> <pull|issue> <target>   target: empty = the current branch's, ? = cannot be told
#   text  <folder> <repo> <file>...                          a text sent to a pull request or an issue
#   push  <folder> <remote> <ref> <commits first>            ref: * = every branch; the last is 1 after a git commit
# A folder is empty when it cannot be told, such as one that does not exist yet.
use strict;
use warnings;
use Cwd qw(realpath);

my $folder = $ARGV[0] // '.';
my (%variables, $commits_first);

my $SHELL_GRAMMAR = qr/(?(DEFINE)
  (?<paren> \( (?: [^()'"\\]++ | \\. | (?&single) | (?&double) | (?&paren) )*+ \) )
  (?<single> ' [^']*+ ' )
  (?<double> " (?: [^"\\\$]++ | \\. | \$(?&paren) | \$ )*+ " )
)/xs;
my %IS_KEYWORD = map { $_ => 1 } qw(then do else elif if while until ! {);
my %IS_WRAPPER = map { $_ => 1 } qw(env sudo timeout gtimeout nohup nice xargs command builtin exec time);

# The short flags that take a value, by gh command; every other short flag is a switch.
my %SHORT_VALUE_FLAGS = (
  'pr merge' => 'AbFtR', 'pr comment' => 'bFR', 'pr review' => 'bFR', 'pr create' => 'aBbFHlmprTtR', 'pr edit' => 'bFBtmR',
  'issue create' => 'abFlmptTR', 'issue comment' => 'bFR', 'issue edit' => 'bFtmR', 'api' => 'FfHXqtp',
);
my $LONG_VALUE_FLAG = qr/^(?:author-email|body|body-file|match-head-commit|subject|repo|assignee|base|head|label|milestone
  |project|reviewer|template|title|recover|attach|field|raw-field|header|hostname|input|jq|method|cache|preview
  |add-.*|remove-(?!milestone).*|push-option|receive-pack|exec)$/x;

my $MERGE_MUTATION = qr/\b(?:mergePullRequest|enablePullRequestAutoMerge|enqueuePullRequest)\b/;
my $POST_MUTATION = qr/\b(?:addComment|updateIssueComment|submitPullRequestReview|(?:add|update)PullRequestReview\w*)\b/;

sub emit {
  my @fields = map { my $field = $_ // ''; $field =~ s/[\n\x1f]/ /g; $field } @_;
  print join("\x1f", @fields), "\n";
}

sub program_of { my $name = $_[0]; $name =~ s{.*/}{}; return $name }

# The folder a path names from another one, or an empty text when it cannot be told.
sub resolve_folder {
  my ($from, $path) = @_;
  $path =~ s/^~(?=\/|$)/$ENV{HOME}/;
  return '' if $path =~ /\$/ || ($path !~ m{^/} && $from eq '');
  $path = "$from/$path" unless $path =~ m{^/};
  return -d $path ? realpath($path) : '';
}

# Splits words into the plain ones and a map of flag name to its values.
sub read_flags {
  my ($short_value_flags, @words) = @_;
  my (@plain, %flags);
  while (@words) {
    my $word = shift @words;
    if ($word eq '--') { push @plain, @words; last }
    if ($word =~ /^--([\w-]+)(?:=(.*))?$/s) {
      push @{ $flags{$1} }, defined $2 ? $2 : $1 =~ $LONG_VALUE_FLAG ? shift(@words) // '' : 1;
    } elsif ($word =~ /^-(\w.*)$/s) {
      my $letters = $1;
      while ($letters =~ s/^(.)//s) {
        my $letter = $1;
        if (index($short_value_flags, $letter) < 0) { push @{ $flags{$letter} }, 1; next }
        $letters =~ s/^=//;
        push @{ $flags{$letter} }, $letters ne '' ? $letters : shift(@words) // '';
        last;
      }
    } else { push @plain, $word }
  }
  return (\@plain, \%flags);
}

sub values_of { my ($flags, @names) = @_; return map { @{ $flags->{$_} // [] } } @names }

sub read_file {
  my $path = $_[0] =~ m{^/} ? $_[0] : "$folder/$_[0]";
  open(my $handle, '<', $path) or return '';
  local $/;
  return <$handle> // '';
}

sub read_gh_api {
  my ($approved, $plain, $flags, @files) = @_;
  my $path = $plain->[1] // '';
  $path =~ s{^(?:https://api\.github\.com)?/}{};
  my @fields = values_of($flags, qw(f F field raw-field));
  push @files, values_of($flags, 'input'), map { /^[^=]*=\@(.+)$/s ? $1 : () } @fields;
  if ($path eq 'graphql') {
    my $query = join "\n", @fields, map { read_file($_) } grep { $_ ne '-' } @files;
    emit('merge', $approved->{merge}) if $query =~ $MERGE_MUTATION;
    return unless $query =~ $POST_MUTATION;
    emit('post', $approved->{post}, $folder, '', 'pull', '?');
    return emit('text', $folder, '', @files);
  }
  my ($method) = values_of($flags, qw(X method));
  $method = @fields || $flags->{input} ? 'POST' : 'GET' unless defined $method;
  return unless uc $method =~ /^(?:POST|PUT|PATCH)$/;
  my ($repo, $kind, $rest) = $path =~ m{^repos/([^/]+/[^/]+)/(pulls|issues)\b/?(.*)$} or return;
  $repo = '' if $repo =~ /\{/;
  return emit('merge', $approved->{merge}) if $kind eq 'pulls' && $rest =~ m{^[^/]+/merge\b};
  my $kind_word = $kind eq 'pulls' ? 'pull' : 'issue';
  if ($rest =~ m{^([^/]+)/(?:comments|reviews)\b}) { emit('post', $approved->{post}, $folder, $repo, $kind_word, $1 =~ /\$/ ? '?' : $1) }
  elsif ($rest =~ m{^comments/}) { emit('post', $approved->{post}, $folder, $repo, $kind_word, '?') }
  emit('text', $folder, $repo, @files);
}

sub read_gh {
  my ($approved, $files, @words) = @_;
  my ($plain) = read_flags('R', @words);
  my $name = ($plain->[0] // '') eq 'api' ? 'api' : join ' ', map { $_ // '' } @$plain[0, 1];
  return unless exists $SHORT_VALUE_FLAGS{$name};
  ($plain, my $flags) = read_flags($SHORT_VALUE_FLAGS{$name}, @words);
  return if $flags->{help} || $flags->{h} || $flags->{'disable-auto'};
  return read_gh_api($approved, $plain, $flags, @$files) if $name eq 'api';
  return emit('merge', $approved->{merge}) if $name eq 'pr merge';
  my ($repo) = (values_of($flags, qw(R repo)), $approved->{repo});
  my $target = $plain->[2] // '';
  ($repo) = $target =~ m{^https?://[^/]+/([^/]+/[^/]+)/} if !$repo && $target =~ m{^https?://};
  $target = '?' if $target =~ /\$/;
  emit('post', $approved->{post}, $folder, $repo, 'pull', $target) if $name =~ /^pr (?:comment|review)$/;
  emit('text', $folder, $repo, @$files, values_of($flags, qw(F body-file)));
}

sub read_git {
  my @words = @_;
  my $git_folder = $folder;
  while (@words && $words[0] =~ /^-/) {
    my $flag = shift @words;
    if ($flag eq '-C') { $git_folder = resolve_folder($git_folder, shift(@words) // '') }
    elsif ($flag =~ /^(?:-c|--git-dir|--work-tree|--namespace)$/) { shift @words }
  }
  my $verb = shift @words // '';
  $commits_first = 1 if $verb eq 'commit';
  return unless $verb eq 'push';
  my ($plain, $flags) = read_flags('o', @words);
  return if grep { $flags->{$_} } qw(d delete n dry-run h help);
  my ($remote, @refs) = @$plain;
  ($remote) = values_of($flags, 'repo') unless defined $remote;
  @refs = $flags->{all} || $flags->{branches} || $flags->{mirror} ? '*' : '' unless @refs;
  for my $ref (@refs) {
    next if $ref =~ /^:./;
    (my $source = $ref) =~ s/^\+|:.*//gs;
    emit('push', $git_folder, $remote, $source, $commits_first);
  }
}

# One simple command: its words, and the files its $(cat <file>) parts name.
sub read_command {
  my ($files, @words) = @_;
  my %assigned;
  while (@words) {
    if ($words[0] =~ /^(\w+)=(.*)$/s) { $assigned{$1} = $2; shift @words }
    elsif ($IS_KEYWORD{ $words[0] }) { shift @words }
    elsif ($IS_WRAPPER{ program_of($words[0]) }) {
      shift @words;
      shift @words while @words && $words[0] !~ /^\w+=/ && program_of($words[0]) !~ /^(?:gh|git|cd|bash|sh|zsh)$/;
    } else { last }
  }
  my $program = @words ? program_of(shift @words) : '';
  if ($program eq '' || $program eq 'export') {
    for my $word (@words) { $assigned{$1} = $2 if $word =~ /^(\w+)=(.*)$/s }
    @variables{ keys %assigned } = values %assigned;
  }
  elsif ($program eq 'for') { $variables{ $words[0] // '' } = '$' }
  elsif ($program =~ /^(?:cd|pushd)$/) { $folder = resolve_folder($folder, (grep { !/^-./ } @words)[0] // $ENV{HOME}) }
  elsif ($program eq 'eval') { read_text(join ' ', @words) }
  elsif ($program =~ /^(?:bash|sh|zsh)$/) {
    while (@words) { if (shift(@words) =~ /^-\w*c$/) { read_text($words[0] // ''); last } }
  }
  elsif ($program eq 'git') { read_git(@words) }
  elsif ($program eq 'gh') {
    my %approved = (merge => $assigned{KC_MERGE_APPROVED}, post => $assigned{KC_POST_APPROVED}, repo => $assigned{GH_REPO});
    read_gh(\%approved, $files, @words);
  }
}

# Reads a part that runs in a shell of its own, so its cd does not last. Returns the file when the part only prints one.
sub read_substitution {
  my $inner = $_[0];
  my $folder_before = $folder;
  read_text($inner);
  $folder = $folder_before;
  return $inner =~ /^\s*(?:cat\s+|<\s*)["']?([^\s"'|;&]+)["']?\s*$/ ? $1 : ();
}

# A $ or backtick part at the current position of $$text: what it stands for. An unknown value keeps its $.
sub read_expansion {
  my ($text, $files) = @_;
  if ($$text =~ /\G\$(?<part>(?&paren))$SHELL_GRAMMAR/gc) { push @$files, read_substitution(substr $+{part}, 1, -1); return '$()' }
  if ($$text =~ /\G`([^`]*)`/gc) { push @$files, read_substitution($1); return '$()' }
  if ($$text =~ /\G\$(?:\{(\w+)\}|(\w+))/gc) { my $name = $1 // $2; return $variables{$name} // $ENV{$name} // "\$$name" }
  $$text =~ /\G(.)/gcs;
  return $1;
}

sub read_double_quoted {
  my ($text, $files) = @_;
  my $value = '';
  pos($text) = 0;
  while (pos($text) < length $text) {
    if ($text =~ /\G([^\\\$`]+)/gc) { $value .= $1 }
    elsif ($text =~ /\G\\(["\\\$`])/gc) { $value .= $1 }
    else { $value .= read_expansion(\$text, $files) }
  }
  return $value;
}

sub read_text {
  my $text = $_[0];
  $text =~ s/\\\n/ /g;
  1 while $text =~ s/(?<!<)<<-?[ \t]*(["']?)([^\s"'<>;&|()\\]+)\1([^\n]*)\n(?:.*?\n)??[ \t]*\2[ \t]*(?=\n|\z)/$3/s;
  my (@words, $word, $skips_next, @files, @outer_folders);
  my $end_word = sub {
    return unless defined $word;
    push @words, $word unless $skips_next;
    ($word, $skips_next) = (undef, 0);
  };
  my $end_command = sub {
    $end_word->();
    read_command([@files], @words) if @words;
    @words = @files = ();
    $skips_next = 0;
  };
  pos($text) = 0;
  while (pos($text) < length $text) {
    if ($text =~ /\G[ \t\r]+/gc) { $end_word->() }
    elsif (!defined $word && $text =~ /\G#[^\n]*/gc) { }
    elsif ($text =~ /\G(?:(?<![^\s;&|(])\d+)?(?:&>>?|<<<|<<-?|>>|>\||<>|[<>]&?)/gc) { $end_word->(); $skips_next = 1 }
    elsif ($text =~ /\G([\n;&|()])/gc) {
      my $sign = $1;
      $end_command->();
      push @outer_folders, $folder if $sign eq '(';
      $folder = pop @outer_folders if $sign eq ')' && @outer_folders;
    }
    elsif ($text =~ /\G(?<part>(?&single))$SHELL_GRAMMAR/gc) { $word = ($word // '') . substr $+{part}, 1, -1 }
    elsif ($text =~ /\G(?<part>(?&double))$SHELL_GRAMMAR/gc) { $word = ($word // '') . read_double_quoted(substr($+{part}, 1, -1), \@files) }
    elsif ($text =~ /\G\\(.)/gcs) { $word = ($word // '') . $1 }
    elsif ($text =~ /\G(?=[\$`])/gc) { my $value = read_expansion(\$text, \@files); $word = ($word // '') . $value }
    elsif ($text =~ /\G([^\s'"\\\$`;&|()<>]+|.)/gcs) { $word = ($word // '') . $1 }
  }
  $end_command->();
}

local $/;
read_text(<STDIN> // '');

#!/usr/bin/env perl
# read-commands.pl <folder> < command text: the merges, posts, texts and pushes a shell command would do, one per line,
# for guard-commands.sh. It reads quotes, comments, heredocs, $(...) and leading words (if, !, env, timeout 60) the way
# a shell does, so what a command only mentions is not listed. A variable set to a literal in the same command is read
# as that, and a target held by a `for` over literal words gives one line for each. Fields are cut by \x1f:
#   merge <approved> <stack split> <folder> <repo> <target>
#   post  <approved> <folder> <repo> <pull|issue> <target>   target: empty = the current branch's, ? = cannot be told
#   open  <steps skipped> <folder> <repo> <base> <head> <commits first> <switched>
#         a pull request to open; empty base or head = the usual one. <switched>: the command leaves the branch first
#   stack <steps skipped> <folder> <repo> <base> <commits first> <switched> <branch or pull request>...
#         the pull requests of a stack to open, bottom first; none named = the stack gh tracks
#   text  <folder> <repo> <words> <file>...                  a text sent to a pull request or an issue
#   push  <folder> <remote> <ref> <words> <commits first>    ref: * = every branch; the last is 1 after a git commit
# <words> is what the command says itself: the texts it writes, and the branch names it pushes.
# A folder is empty when it cannot be told, such as one that does not exist yet.
use strict;
use warnings;
use Cwd qw(realpath);

my $folder = $ARGV[0] // '.';
my (@pushed_folders, %variables, %variable_files, %loops, @heredocs, @words_so_far, %written_files);
# What an earlier part of the command did: made a commit, moved the branch, left the branch.
my ($commits_first, $moves_branch, $leaves_branch);
# The files the last command read out, for a pipe or a $(...) around it.
my @printed_files;

my $SHELL_GRAMMAR = qr/(?(DEFINE)
  (?<paren> \( (?: [^()'"\\\$]++ | \\. | \$(?&single_escaped) | (?&single) | (?&double) | (?&paren) | \$ )*+ \) )
  (?<single> ' [^']*+ ' )
  (?<single_escaped> (?<=\$) ' (?: [^'\\]++ | \\. )*+ ' )
  (?<double> " (?: [^"\\\$]++ | \\. | \$(?&paren) | \$ )*+ " )
)/xs;
my %IS_KEYWORD = map { $_ => 1 } qw(then do else elif if while until ! {);
my %IS_WRAPPER = map { $_ => 1 } qw(env sudo timeout gtimeout nohup nice xargs command builtin exec time);
my $FOLLOWED_PROGRAM = qr/^(?:gh|git|cd|bash|sh|zsh)$/;
# Their words are places and searches, not a text the command writes.
my $WRITES_NO_TEXT = qr/^(?:cd|pushd|popd|ls|find|grep|rg|git)$/;

# The short flags that take a value, by gh command; every other short flag is a switch.
my %SHORT_VALUE_FLAGS = (
  'pr merge' => 'AbFtR', 'pr comment' => 'bFR', 'pr review' => 'bFR', 'pr create' => 'aBbFHlmprTtR', 'pr edit' => 'bFBtmR',
  'pr close' => 'cR', 'pr reopen' => 'cR', 'pr checkout' => 'bR',
  'issue create' => 'abFlmptTR', 'issue comment' => 'bFR', 'issue edit' => 'bFtmR', 'issue close' => 'crR', 'issue reopen' => 'cR',
  'api' => 'FfHXqtp', 'stack merge' => '', 'stack submit' => '', 'stack link' => '',
);
my $LONG_VALUE_FLAG = qr/^(?:author-email|body|body-file|match-head-commit|subject|repo|assignee|base|head|label|milestone
  |project|reviewer|template|title|recover|attach|field|raw-field|header|hostname|input|jq|method|cache|preview|reason
  |remote|add-.*|remove-(?!milestone).*|merge-method|push-option|receive-pack|exec)$/x;

my $MERGE_MUTATION = qr/\b(?:mergePullRequest|enablePullRequestAutoMerge|enqueuePullRequest)\b/;
my $OPEN_MUTATION = qr/\bcreatePullRequest\b/;
my $POST_MUTATION = qr/\b(?:addComment|updateIssueComment|submitPullRequestReview|(?:add|update)PullRequestReview\w*)\b/;

sub emit {
  my @fields = map { my $field = $_ // ''; $field =~ s/[\n\x1f]/ /g; $field } @_;
  print join("\x1f", @fields), "\n";
}

sub program_of { my $name = $_[0]; $name =~ s{.*/}{}; return $name }

sub expand_home { my $path = $_[0]; $path =~ s/^~(?=\/|$)/$ENV{HOME}/; return $path }

# The folder a path names from another one, or an empty text when it cannot be told.
sub resolve_folder {
  my ($from, $path) = ($_[0], expand_home($_[1]));
  return '' if $path !~ m{^/} && $from eq '';
  $path = "$from/$path" unless $path =~ m{^/};
  return -d $path ? realpath($path) : '';
}

# Splits words into the plain ones and a map of flag name to its values.
sub read_flags {
  my ($short_value_flags, $long_value_flag, @words) = @_;
  my (@plain, %flags);
  while (@words) {
    my $word = shift @words;
    if ($word eq '--') { push @plain, @words; last }
    if ($word =~ /^--([\w-]+)(?:=(.*))?$/s) {
      my ($name, $value) = ($1, $2);
      if (!defined $value) { $value = $name =~ $long_value_flag ? shift @words : 1 }
      push @{ $flags{$name} }, $value // '';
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
  my $path = expand_home($_[0]);
  $path = "$folder/$path" unless $path =~ m{^/};
  open(my $handle, '<', $path) or return '';
  local $/;
  return <$handle> // '';
}

# A text on its way to a pull request or an issue. "-" is what a pipe or a heredoc holds, which is read there, and the
# words that wrote a file in this same command are in @words_so_far.
sub emit_text {
  my ($repo, $words, @files) = @_;
  my %is_file = map { $_ => 1 } @files;
  my @said = grep { !$is_file{$_} && !/=\@/ } @$words;
  my @unread = grep { $_ ne '-' && !$written_files{$_} } @files;
  emit('text', $folder, $repo, join(' ', @words_so_far, @said), map { expand_home($_) } @unread);
}

# The targets a word stands for: each word of a `for` for its variable. Any other variable stays as written.
sub list_targets {
  my $target = $_[0];
  return $target =~ /^\$(\w+)$/ && $loops{$1} ? @{ $loops{$1} } : $target;
}

sub emit_post {
  my ($approved, $repo, $kind, $target) = @_;
  emit('post', $approved->{post}, $folder, $repo, $kind, $_) for list_targets($target);
}

# A pull request to open. A head held by a `for` over literal words gives one line for each.
sub emit_open {
  my ($approved, $repo, $base, $head) = @_;
  emit('open', $approved->{skipped}, $folder, $repo, $base, $_, $commits_first, $leaves_branch) for list_targets($head // '');
}

# The head and base a call to the API names, from its fields, the files it reads or the query itself. A head that is in
# none of them cannot be told.
sub emit_api_open {
  my ($approved, $repo, $text, $head_name, $base_name, @fields) = @_;
  my %value;
  for my $name ($head_name, $base_name) {
    ($value{$name}) = map { /^$name=(.*)$/s ? $1 : () } @fields;
    ($value{$name}) = $text =~ /\b$name\\?"?\s*:\s*\\?"([^"\\\$]+)/ unless defined $value{$name};
  }
  emit_open($approved, $repo, $value{$base_name}, $value{$head_name} // '$head');
}

# A merge, with what the person said about it.
sub emit_merge {
  my ($approved, $repo, $target) = @_;
  emit('merge', @$approved{qw(merge split)}, $folder, $repo, $_) for list_targets($target);
}

sub read_gh_api {
  my ($approved, $words, $files, $plain, $flags) = @_;
  my $path = $plain->[1] // '';
  $path =~ s{^(?:https://api\.github\.com)?/}{};
  my @fields = values_of($flags, qw(f F field raw-field));
  my @files = (@$files, values_of($flags, 'input'), map { /^[^=]*=\@(.+)$/s ? $1 : () } @fields);
  if ($path eq 'graphql') {
    my $query = join "\n", @fields, @heredocs, map { read_file($_) } @files;
    emit_merge($approved, '', '?') if $query =~ $MERGE_MUTATION;
    emit_api_open($approved, '', $query, 'headRefName', 'baseRefName', @fields) if $query =~ $OPEN_MUTATION;
    emit_post($approved, '', 'pull', '?') if $query =~ $POST_MUTATION;
    emit_text('', $words, @files) if $query =~ /\bmutation\b/;
    return;
  }
  my ($method) = values_of($flags, qw(X method));
  $method = @fields || $flags->{input} ? 'POST' : 'GET' unless defined $method;
  return unless uc($method) =~ /^(?:POST|PUT|PATCH)$/;
  # A repo held in one variable has no slash.
  my ($repo, $section, $rest) = $path =~ m{^repos/([^/]+/[^/]+|[^/]*\$[^/]*)/(pulls|issues)\b/?(.*)$} or return;
  $repo = $approved->{repo} if $repo =~ /\{/;
  return emit_merge($approved, $repo, $1) if $section eq 'pulls' && $rest =~ m{^([^/]+)/merge\b};
  my $target_kind = $section eq 'pulls' ? 'pull' : 'issue';
  my $target_kind = $section eq 'pulls' ? 'pull' : 'issue';
  emit_api_open($approved, $repo, join("\n", @heredocs, map { read_file($_) } @files), 'head', 'base', @fields)
    if $section eq 'pulls' && $rest eq '' && uc($method) eq 'POST';
  return emit_merge($approved, $repo, $1) if $section eq 'pulls' && $rest =~ m{^([^/]+)/merge\b};
  if ($rest =~ m{^([^/]+)/(?:comments|reviews)\b}) { emit_post($approved, $repo, $target_kind, $1) }
  elsif ($rest =~ m{^comments/}) { emit_post($approved, $repo, $target_kind, '?') }
  elsif ($rest =~ m{^comments/}) { emit_post($approved, $repo, $target_kind, '?') }
  emit_text($repo, $words, @files);
}

sub read_gh {
  my ($approved, $target_from_stdin, $files, @words) = @_;
  my ($plain) = read_flags('R', $LONG_VALUE_FLAG, @words);
  my $name = ($plain->[0] // '') eq 'api' ? 'api' : join ' ', map { $_ // '' } @$plain[0, 1];
  $name =~ s/ new$/ create/;
  $moves_branch = $leaves_branch = 1 if $name =~ /^stack (?:add|checkout|switch|up|down|top|bottom|trunk)$/;
  return unless exists $SHORT_VALUE_FLAGS{$name};
  # --comment holds a text here; on a review it is a switch.
  my $closes = $name =~ / (?:close|reopen)$/;
  ($plain, my $flags) = read_flags($SHORT_VALUE_FLAGS{$name}, $closes ? qr/^(?:comment|reason|repo)$/ : $LONG_VALUE_FLAG, @words);
  return if $flags->{help} || $flags->{h} || $flags->{'disable-auto'};
  return read_gh_api($approved, \@words, $files, $plain, $flags) if $name eq 'api';
  if ($name eq 'pr checkout') { $moves_branch = $leaves_branch = 1; return }
  return if $closes && !values_of($flags, qw(c comment));
  my ($repo) = (values_of($flags, qw(R repo)), $approved->{repo});
  my $target = $plain->[2] // ($target_from_stdin || $leaves_branch ? '?' : '');
  my $target_kind = $name =~ /^pr / ? 'pull' : 'issue';
  # A link says which repo, whatever the flag says.
  ($repo, $target) = ($1, $2) if $target =~ m{^https?://[^/]+/([^/]+/[^/]+)/(?:pull|issues)/(\d+)};
  return emit_merge($approved, $repo, $target) if $name eq 'pr merge';
  # A whole stack lands in the right order by itself.
  return emit_merge($approved, $repo, '?') if $name eq 'stack merge';
  emit_post($approved, $repo, $target_kind, $target) if $name =~ / (?:comment|review|close|reopen)$/;
  my ($base) = values_of($flags, qw(B base));
  emit_open($approved, $repo, $base, (values_of($flags, qw(H head)))[0]) if $name eq 'pr create' && !$flags->{'dry-run'};
  emit('stack', $approved->{skipped}, $folder, $repo, $base, $commits_first, $leaves_branch, @$plain[2 .. $#$plain])
    if $name =~ /^stack (?:submit|link)$/;
  emit_text($repo, \@words, @$files, values_of($flags, qw(F body-file)));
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
  if ($verb eq 'commit') { $commits_first = 1; push @words_so_far, @words }
  $moves_branch = 1 if $verb =~ /^(?:checkout|switch|merge|rebase|cherry-pick|pull|reset|am)$/;
  # A checkout after -- takes files, not another branch.
  $leaves_branch = 1 if $verb eq 'switch' || $verb eq 'checkout' && !grep { $_ eq '--' } @words;
  return unless $verb eq 'push';
  my ($plain, $flags) = read_flags('o', $LONG_VALUE_FLAG, @words);
  return if grep { $flags->{$_} } qw(d delete n dry-run h help);
  my ($remote, @refs) = @$plain;
  ($remote) = values_of($flags, 'repo') unless defined $remote;
  @refs = $flags->{all} || $flags->{branches} || $flags->{mirror} ? '*' : '' unless @refs;
  for my $ref (@refs) {
    next if $ref =~ /^:./;
    (my $source = $ref) =~ s/^\+|:.*//gs;
    # The branch checked out now is not the one the push will find.
    $source = '*' if $moves_branch && $source =~ /^(?:HEAD)?$/;
    emit('push', $git_folder, $remote, $source, join(' ', $ref, $commits_first ? @words_so_far : ()), $commits_first);
  }
}

# Reads a part that runs in a shell of its own, so its cd does not last.
sub read_in_own_shell {
  my $folder_before = $folder;
  read_text($_[0]);
  $folder = $folder_before;
}

sub read_shell {
  my ($heredocs, @words) = @_;
  while (@words && $words[0] =~ /^-/) {
    return read_in_own_shell($words[0] // '') if shift(@words) =~ /^-\w*c$/;
  }
  # With no script file, it runs what comes in.
  read_in_own_shell($_) for @words ? () : @$heredocs;
}

# One simple command: its words, the files it is given and the heredocs that go into it.
sub read_command {
  my ($files, $heredocs, @words) = @_;
  my (%assigned, $target_from_stdin);
  @printed_files = ();
  while (@words) {
    if ($words[0] =~ /^(\w+)=(.*)$/s) { $assigned{$1} = $2; shift @words }
    elsif ($IS_KEYWORD{ $words[0] }) { shift @words }
    elsif ($IS_WRAPPER{ program_of($words[0]) }) {
      $target_from_stdin = 1 if program_of($words[0]) eq 'xargs';
      # The wrapper's own flags and values, such as the 60 of timeout 60, go too.
      shift @words while @words && $words[0] !~ /^\w+=/ && program_of($words[0]) !~ $FOLLOWED_PROGRAM;
    } else { last }
  }
  my $program = @words ? program_of(shift @words) : '';
  if ($program eq '' || $program eq 'export') {
    for my $word (@words) { $assigned{$1} = $2 if $word =~ /^(\w+)=(.*)$/s }
    @variables{ keys %assigned } = values %assigned;
    $variable_files{$_} = [@$files] for keys %assigned;
    @printed_files = @$files;
  }
  elsif ($program eq 'for') {
    my ($name, $in, @values) = @words;
    return unless defined $name;
    $variables{$name} = "\$$name";
    delete $loops{$name};
    my $are_literal = !grep { !m{^[\w./:-]+$} } @values;
    $loops{$name} = \@values if ($in // '') eq 'in' && @values && $are_literal;
  }
  elsif ($program eq 'popd') { $folder = pop @pushed_folders if @pushed_folders }
  elsif ($program =~ /^(?:cd|pushd)$/) {
    push @pushed_folders, $folder if $program eq 'pushd';
    $folder = resolve_folder($folder, (grep { !/^-./ } @words)[0] // $ENV{HOME});
  }
  elsif ($program eq 'eval') { read_text(join ' ', @words) }
  elsif ($program =~ /^(?:bash|sh|zsh)$/) { read_shell($heredocs, @words) }
  elsif ($program eq 'git') { read_git(@words) }
  elsif ($program eq 'gh') {
    my %approved = (merge => $assigned{KC_MERGE_APPROVED}, split => $assigned{KC_STACK_SPLIT}, post => $assigned{KC_POST_APPROVED},
      skipped => $assigned{KC_STEPS_SKIPPED}, repo => $assigned{GH_REPO} // $variables{GH_REPO} // $ENV{GH_REPO});
    read_gh(\%approved, $target_from_stdin, $files, @words);
  }
  elsif ($program eq 'cat') { @printed_files = (@$files, grep { !/^-/ } @words) }
  $written_files{$_} = 1 for $program eq 'tee' ? grep { !/^-/ } @words : ();
  push @words_so_far, @words, values %assigned unless $program =~ $WRITES_NO_TEXT || $program =~ /^(?:gh|cat|tee)$/;
}

sub read_substitution {
  my ($inner, $files) = @_;
  read_in_own_shell($inner);
  push @$files, @printed_files;
  return '$()';
}

# A $ or backtick part at the current position of $$text: what it stands for. An unknown value keeps its $.
sub read_expansion {
  my ($text, $files) = @_;
  if ($$text =~ /\G\$(?<part>(?&paren))$SHELL_GRAMMAR/gc) { return read_substitution(substr($+{part}, 1, -1), $files) }
  if ($$text =~ /\G`([^`]*)`/gc) { return read_substitution($1, $files) }
  if ($$text =~ /\G\$(?:\{(\w+)\}|(\w+))/gc) {
    my $name = $1 // $2;
    push @$files, @{ $variable_files{$name} // [] };
    return $variables{$name} // $ENV{$name} // "\$$name";
  }
  $$text =~ /\G(.)/gcs;
  return $1;
}

sub read_double_quoted {
  my ($text, $files) = @_;
  my $value = '';
  pos($text) = 0;
  while (pos($text) < length $text) {
    if ($text =~ /\G([^\\\$`]+)/gc) { $value .= $1 }
    elsif ($text =~ /\G\\\n/gc) { }
    elsif ($text =~ /\G\\(["\\\$`])/gc) { $value .= $1 }
    else { $value .= read_expansion(\$text, $files) }
  }
  return $value;
}

sub read_text {
  my $text = $_[0];
  # Each heredoc's body moves to @heredocs, and a here-string holding its number takes the place of its opening; the
  # rest of that line stays. <<< is no heredoc.
  1 while $text =~ s{(?<!<)<<-?[ \t]*(["']?)([^\s"'<>;&|()\\]+)\1([^\n]*)\n(.*?\n)??[ \t]*\2[ \t]*(?=\n|\z)}
    { push @heredocs, $4 // ''; push @words_so_far, $heredocs[-1]; "<<< \x02$#heredocs$3" }se;
  my (@words, $word, $redirect, @files, @heredocs_in, @outer_folders);
  my $end_word = sub {
    return unless defined $word;
    if (!defined $redirect) { push @words, $word }
    elsif ($word =~ /^\x02(\d+)$/) { push @heredocs_in, $heredocs[$1] }
    elsif ($redirect eq '<') { push @files, $word }
    elsif ($redirect =~ />/) { $written_files{$word} = 1 }
    ($word, $redirect) = ();
  };
  my $end_command = sub {
    my $sign = $_[0];
    $end_word->();
    read_command([@files], [@heredocs_in], @words) if @words || @files;
    @words = @heredocs_in = ();
    @files = $sign eq '|' ? @printed_files : ();
    $redirect = undef;
  };
  pos($text) = 0;
  while (pos($text) < length $text) {
    if ($text =~ /\G[ \t\r]+/gc) { $end_word->() }
    elsif ($text =~ /\G\\\n/gc) { }
    elsif (!defined $word && $text =~ /\G#[^\n]*/gc) { }
    elsif ($text =~ /\G(?:(?<![^\s;&|(])\d+)?(&>>?|<<<|>>|>\||<>|[<>]&?)/gc) { my $sign = $1; $end_word->(); $redirect = $sign }
    elsif ($text =~ /\G([\n;()]|&&?|\|\|?)/gc) {
      my $sign = $1;
      $end_command->($sign);
      push @outer_folders, $folder if $sign eq '(';
      $folder = pop @outer_folders if $sign eq ')' && @outer_folders;
    }
    elsif ($text =~ /\G\$(?<part>(?&single_escaped))$SHELL_GRAMMAR/gc) { (my $value = substr $+{part}, 1, -1) =~ s/\\(.)/$1/gs; $word = ($word // '') . $value }
    elsif ($text =~ /\G(?<part>(?&single))$SHELL_GRAMMAR/gc) { $word = ($word // '') . substr $+{part}, 1, -1 }
    elsif ($text =~ /\G(?<part>(?&double))$SHELL_GRAMMAR/gc) { my $value = read_double_quoted(substr($+{part}, 1, -1), \@files); $word = ($word // '') . $value }
    elsif ($text =~ /\G\\(.)/gcs) { $word = ($word // '') . $1 }
    elsif ($text =~ /\G(?=[\$`])/gc) { my $value = read_expansion(\$text, \@files); $word = ($word // '') . $value }
    elsif ($text =~ /\G([^\s'"\\\$`;&|()<>]+|.)/gcs) { $word = ($word // '') . $1 }
  }
  $end_command->('');
}

# A command that makes it loop ends it here, so it cannot run on after the hook is gone.
alarm 5;
local $/;
read_text(<STDIN> // '');

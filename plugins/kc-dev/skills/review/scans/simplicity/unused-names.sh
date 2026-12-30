#!/usr/bin/env bash
# A name the diff declares that nothing uses: a function, constant, class, type or method that only exists, one only
# its tests use, or an export its own file alone uses. TypeScript, JavaScript, Ruby, Python and Go.
#
# Usage: unused-names.sh <diff-file|-> [repo-root]
# Searches each name as a whole word in the repo's tracked and untracked code (repo-root, default the current
# directory), comment lines left out. A TypeScript or JavaScript name another file declares for itself is that file's
# own. Left alone, since a framework calls them: the exports of a route file, default exports, story files, Ruby's
# initialize, perform, call, up, down, change and the controller actions, migrations, dunder methods, and Go's main,
# init and tests. A Ruby caller may build a name (`send`, `define_method`), so those hits say so.
# Prints `path:line: text [<why> <name>]` per hit. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}
work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT

# A TypeScript or JavaScript declaration, with its export, default and name. Both readings below use it.
export KC_DECLARATION='^\s*(export\s+)?(default\s+)?(?:declare\s+)?(?:abstract\s+)?(?:async\s+)?(?:const\s+enum|function\s*\*?|const|let|class|type|interface|enum)\s+([A-Za-z_$][A-Za-z0-9_$]*)'

# One declared name per line: name, path, line, language, exported (1 or 0), the line's text.
kc_added_lines "$1" | perl -ne '
  chomp;
  my ($path, $line, $text) = split /\t/, $_, 3;
  next if $path =~ /\.stories\./ || $path =~ m{(^|/)db/migrate/};
  my ($language, $exported, @names) = ("", 0);
  if ($path =~ /\.[cm]?[jt]sx?$/) {
    $language = "js";
    my $is_route = $path =~ m{(^|/)(page|layout|loading|error|not-found|route|template|default|middleware|instrumentation|global-error|sitemap|robots|manifest|icon|opengraph-image)\.[jt]sx?$} || $path =~ m{(^|/)pages/};
    if ($text =~ /$ENV{KC_DECLARATION}\s*(?=[=(<:{;]|extends\b|implements\b|$)/) {
      my ($export, $default, $name) = ($1, $2, $3);
      my $is_framework_export = $default || $export && $is_route;
      ($exported, @names) = ($export ? 1 : 0, $name) unless $is_framework_export;
    }
  } elsif ($path =~ /\.(rb|rake)$/) {
    $language = "rb";
    if ($text =~ /^\s*def\s+(?:self\.)?([A-Za-z_]\w*)/) { @names = $1 }
    elsif ($text =~ /^\s*(?:class|module)\s+(?:\w+::)*([A-Z]\w*)/) { @names = $1 }
    elsif ($text =~ /^\s*([A-Z][A-Z0-9_]+)\s*=(?!=)/) { @names = $1 }
    elsif ($text =~ /^\s*scope\s+:(\w+)/) { @names = $1 }
    elsif ($text =~ /^\s*attr_(?:reader|writer|accessor)\s+(.*)/) { @names = $1 =~ /:(\w+)/g }
    @names = grep { !/^(?:initialize|perform|call|up|down|change|index|show|new|create|edit|update|destroy)$/ } @names;
  } elsif ($path =~ /\.py$/) {
    $language = "py";
    @names = $1 if $text =~ /^\s*(?:async\s+)?(?:def|class)\s+([A-Za-z_]\w*)/;
    @names = grep { !/^__.*__$/ && !/^[Tt]est/ } @names;
  } elsif ($path =~ /\.go$/) {
    $language = "go";
    @names = $1 if $text =~ /^func\s+(?:\([^)]*\)\s*)?([A-Za-z_]\w*)/;
    @names = grep { !/^(?:main|init|(?:Test|Benchmark|Example|Fuzz)\w*)$/ } @names;
  }
  print join("\t", $_, $path, $line, $language, $exported, $text), "\n" for @names;
' > "$work_dir/declared.tsv"
[ -s "$work_dir/declared.tsv" ] || exit 0
cut -f1 "$work_dir/declared.tsv" | sort -u > "$work_dir/names"

# A name nothing matches makes git grep exit 1.
git -C "$repo_root" grep --no-color --untracked -I -z -n -w -F -f "$work_dir/names" -- \
  '*.ts' '*.tsx' '*.js' '*.jsx' '*.mjs' '*.cjs' '*.mts' '*.cts' '*.vue' '*.svelte' '*.html' \
  '*.rb' '*.rake' '*.erb' '*.haml' '*.slim' '*.jbuilder' '*.arb' '*.py' '*.go' > "$work_dir/matches" || [ "$?" -eq 1 ]

KC_TEST=$KC_TEST_PATHS perl -e '
  use strict; use warnings;
  my ($declared_path, $matches_path, $repo_root) = @ARGV;
  my (@declared, %is_name);
  open(my $declared, "<", $declared_path) or die; 
  while (<$declared>) { chomp; my @field = split /\t/, $_, 6; push @declared, \@field; $is_name{ $field[0] } = 1 }
  my (%uses, %declares, %is_default);
  open(my $matches, "<", $matches_path) or die;
  while (<$matches>) {
    chomp;
    my ($path, $line, $text) = split /\0/, $_, 3;
    next if $text =~ m{^\s*(?://|\*|/\*|#)};
    my $is_js = $path =~ /\.(?:[cm]?[jt]sx?|vue|svelte)$/;
    if ($is_js && $text =~ /$ENV{KC_DECLARATION}/) {
      $declares{$3}{$path} = $line;
    }
    $is_default{$path}{$1} = 1 if $is_js && $text =~ /^\s*export\s+default\s+(?:\w+\()?([A-Za-z_\$][\w\$]*)\)?;?\s*$/;
    my %seen;
    for my $name ($text =~ /[A-Za-z_\$][\w\$]*/g) { push @{ $uses{$name} }, [$path, $line] if $is_name{$name} && !$seen{$name}++ }
  }
  # A file can import a name and declare it again in an inner scope; then it is a user.
  sub imports_name {
    my ($path, $name) = @_;
    open(my $file, "<", "$repo_root/$path") or return 0;
    local $/;
    return (<$file> // "") =~ /\bimport\b[^;\x27"]*(?<![\w\x24])\Q$name\E(?![\w\x24])[^;\x27"]*\bfrom\b/;
  }
  for (@declared) {
    my ($name, $path, $line, $language, $exported, $text) = @$_;
    next if $is_default{$path}{$name};
    my ($own, $code, $tests) = (0, 0, 0);
    for my $use (@{ $uses{$name} // [] }) {
      my ($use_path, $use_line) = @$use;
      if ($use_path eq $path) { $own++ unless $use_line == $line; next }
      # Another file that declares the name uses its own.
      next if $language eq "js" && $declares{$name}{$use_path} && !imports_name($use_path, $name);
      if ($use_path =~ $ENV{KC_TEST}) { $tests++ } else { $code++ }
    }
    next if $code;
    my $why;
    if (!$own && !$tests) { $why = "nothing uses $name" }
    elsif (!$own && $path !~ $ENV{KC_TEST}) { $why = "only tests use $name" }
    elsif ($own && $exported && !$tests) { $why = "exported, used only in its own file: $name" }
    else { next }
    $why .= "; a caller may build the name" if $language eq "rb";
    print "$path:$line: $text [$why]\n";
  }
' "$work_dir/declared.tsv" "$work_dir/matches" "$repo_root"

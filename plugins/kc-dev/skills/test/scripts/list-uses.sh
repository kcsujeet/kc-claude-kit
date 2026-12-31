#!/usr/bin/env bash
# Lists everything a change touches, as the rows of its try-out: each changed code file, and under it each file that
# uses it directly.
#
# Usage: list-uses.sh [<base>] --out <file>
#   <base>   compared from where the branch left it (default: origin's default branch)
# TypeScript and JavaScript: a user imports the file, by a relative path, a package's name or an alias (a tsconfig.json
# path too; one that extends another file's paths is not followed), and an index
# file that re-exports it is followed to its own users. Other languages: a user names a class or module the file
# defines (a shell script: its file name). Users that are tests or stories are left out, and a path is listed once.
# A new version kept beside the old one (next/Field.tsx or NewField.tsx beside Field.tsx) gets a row to compare the two.
# The first line of <file> is `head <sha><TAB><branch>`, each row `[<number>] <path>`. Answer the rows as
# check-tried.sh says. Exits 1 when the repo cannot be read, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
plugin_root=$(cd "$script_dir/../../.." && pwd)
# shellcheck source=../../review/scripts/lib/diff-lines.sh
. "$plugin_root/skills/review/scripts/lib/diff-lines.sh"

usage() { echo "usage: list-uses.sh [<base>] --out <file>" >&2; exit 2; }
base="" out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out) out=${2:-}; [ -n "$out" ] || usage; shift ;;
    -*) usage ;;
    *) [ -z "$base" ] || usage; base=$1 ;;
  esac
  shift
done
[ -n "$out" ] || usage
case "$out" in /*) ;; *) out=$PWD/$out ;; esac

repo_root=$(git rev-parse --show-toplevel 2> /dev/null) || { echo "list-uses.sh: not inside a git repo" >&2; exit 1; }
cd "$repo_root"
[ -n "$base" ] || base=$(bash "$plugin_root/scripts/default-branch.sh") || { echo "list-uses.sh: no default branch found; name the base" >&2; exit 1; }
merge_base=$(git merge-base "$base" HEAD) || { echo "list-uses.sh: no common history with $base" >&2; exit 1; }
changed=$(mktemp)
trap 'rm -f "$changed"' EXIT
bash "$plugin_root/scripts/changed-code-files.sh" "$merge_base" > "$changed"
printf 'head %s\t%s\n' "$(git rev-parse HEAD)" "$(git symbolic-ref --quiet --short HEAD || true)" > "$out"

git -c core.quotePath=false ls-files --cached --others --exclude-standard |
  KC_SUFFIXES=$KC_MODULE_SUFFIXES KC_CHANGED_FILE=$changed KC_TEST="$KC_TEST_PATHS|\.stories\." perl -e '
  use strict; use warnings;
  chomp(my @files = <STDIN>);
  @files = grep { -f $_ } @files;
  my %exists = map { $_ => 1 } @files;
  my $JS = qr/\.(?:[cm]?[jt]sx?|vue|svelte)$/;
  my @SUFFIXES = ("", split " ", $ENV{KC_SUFFIXES});
  my %text;
  sub get_text { my ($path) = @_; return $text{$path} //= do { local $/; open(my $file, "<", $path) or return ""; <$file> // "" } }
  sub get_folder { my ($path) = @_; return $path =~ m{^(.*)/} ? $1 : "" }
  sub join_path {
    my @parts;
    for my $part (map { split m{/} } grep { $_ ne "" } @_) {
      if ($part eq "..") { pop @parts } elsif ($part ne ".") { push @parts, $part }
    }
    return join "/", @parts;
  }
  sub find_file {
    my ($path) = @_;
    for (@SUFFIXES) { return "$path$_" if $exists{"$path$_"} }
    # An ES module names the file it is built to: "./a.js" for a.ts.
    my ($stem) = $path =~ /^(.*)\.[cm]?jsx?$/ or return;
    for (qw(.ts .tsx .mts .cts)) { return "$stem$_" if $exists{"$stem$_"} }
    return;
  }

  # Each package by its name and by its folder, with the paths its manifest exports and imports.
  my (%package_folder, %manifest);
  for my $path (grep { m{(^|/)package\.json$} } @files) {
    my $json = get_text($path);
    $manifest{ get_folder($path) } = $json;
    $package_folder{$1} = get_folder($path) if $json =~ /"name"\s*:\s*"([^"]+)"/;
  }
  # The file a manifest entry such as "./*": "./src/*/index.ts" gives a name.
  sub find_mapped {
    my ($folder, $name) = @_;
    my $json = $manifest{$folder} // return;
    while ($json =~ /"([.#][^"]*)"\s*:\s*(?:\{[^{}]*?:\s*)?"(\.[^"]*)"/g) {
      my ($key, $value) = ($1, $2);
      my ($before, $after) = split /\*/, $key, 2;
      my $part = "";
      if (defined $after) { next unless $name =~ /^\Q$before\E(.+)\Q$after\E$/; $part = $1 } else { next unless $name eq $key }
      $value =~ s/\*/$part/g;
      my $found = find_file(join_path($folder, $value));
      return $found if defined $found;
    }
    return;
  }
  sub get_package_of { my ($path) = @_; my $folder = get_folder($path); $folder = get_folder($folder) while $folder ne "" && !exists $manifest{$folder}; return $folder }

  # The file a tsconfig.json alias such as "@ui/*": ["../ui/src/*"] gives a name, from the folder that holds it.
  sub find_aliased {
    my ($folder, $name) = @_;
    my $config = $folder eq "" ? "tsconfig.json" : "$folder/tsconfig.json";
    return unless $exists{$config};
    my $json = get_text($config);
    my ($base) = $json =~ /"baseUrl"\s*:\s*"([^"]*)"/;
    my ($paths) = $json =~ /"paths"\s*:\s*\{([^{}]*)\}/ or return;
    while ($paths =~ /"([^"]+)"\s*:\s*\[\s*"([^"]+)"/g) {
      my ($key, $value) = ($1, $2);
      my ($before, $after) = split /\*/, $key, 2;
      my $part = "";
      if (defined $after) { next unless $name =~ /^\Q$before\E(.+)\Q$after\E$/; $part = $1 } else { next unless $name eq $key }
      $value =~ s/\*/$part/g;
      my $found = find_file(join_path($folder, $base // "", $value));
      return $found if defined $found;
    }
    return;
  }

  sub resolve_import {
    my ($name, $from) = @_;
    $name =~ s/\?.*//;
    return find_file(join_path(get_folder($from), $name)) if $name =~ /^\./;
    my $own = get_package_of($from);
    return find_mapped($own, $name) if $name =~ /^#/;
    my $aliased = find_aliased($own, $name);
    return $aliased if defined $aliased;
    for my $package (sort { length $b <=> length $a } keys %package_folder) {
      next unless $name eq $package || index($name, "$package/") == 0;
      my $sub = substr($name, length $package); $sub =~ s{^/}{};
      my $folder = $package_folder{$package};
      my $entry = $sub eq "" ? "index" : $sub;
      return find_mapped($folder, $sub eq "" ? "." : "./$sub") // find_file(join_path($folder, $entry)) // find_file(join_path($folder, "src", $entry));
    }
    # A bare name with no slash is a library\x27s, not a path from the package\x27s root.
    return unless $name =~ m{/};
    (my $rest = $name) =~ s{^[@~]/}{};
    for my $root ("", "src", "app") { my $found = find_file(join_path($own, $root, $rest)); return $found if defined $found }
    return;
  }

  # The version a changed file is made to replace: the same name and folder, once a word such as "next" or "new" is off.
  my $VERSION = qr/next|new|updated|rebuilt|old|legacy|v\d+/i;
  my %without_version;
  # A framework names these by the folder, where "new" is an address: orders/new/page.tsx.
  my $ROUTE_FILE = qr/^\+?(?:page|layout|route|loading|error|template|default|not-found)$/;
  sub drop_version {
    my ($path) = @_;
    my ($folder, $name, $ending) = $path =~ m{^(.*/)?([^/.]+)(\.\w+)$} or return "";
    return "" if $name eq "index" || $name =~ $ROUTE_FILE;
    $folder = join "/", grep { !/^(?:$VERSION)$/ } split m{/}, $folder // "";
    # The word stands alone: NewField and new-field, not Newsletter.
    $name =~ s/^(?:$VERSION)(?=[A-Z])|^(?:$VERSION)[-_]|[-_](?:$VERSION)$|(?<=[a-z])(?:Next|New|Updated|Rebuilt|Old|Legacy|V\d+)$//;
    return $folder eq "" ? "$name$ending" : "$folder/$name$ending";
  }
  # The one with no such word when there is one: two new versions are each compared with it, not with each other.
  sub find_other_version {
    my ($path) = @_;
    if (!%without_version) { push @{ $without_version{ drop_version($_) } }, $_ for @files }
    my $bare = drop_version($path);
    return if $bare eq "";
    return $bare if $exists{$bare} && $bare ne $path;
    return (grep { $_ ne $path } @{ $without_version{$bare} })[0];
  }

  my (%importers, %passes_on);
  my $are_imports_read;
  sub read_imports {
    return if $are_imports_read++;
    for my $path (grep { $_ =~ $JS } @files) {
      my $text = get_text($path);
      while ($text =~ /(?:\bfrom\s*|\bimport\s*\(?\s*|\brequire\s*\(\s*)([\x27"])([^\x27"\n]+)\1/g) {
        my $found = resolve_import($2, $path);
        $importers{$found}{$path} = 1 if defined $found;
      }
      while ($text =~ /\bexport\s+(?:type\s+)?(?:\*(?:\s+as\s+\w+)?|\{[^}]*\})\s*from\s*([\x27"])([^\x27"\n]+)\1/g) {
        my $found = resolve_import($2, $path);
        $passes_on{$path}{$found} = 1 if defined $found;
      }
    }
  }
  sub find_importers {
    my ($path, $seen) = @_;
    my @users;
    for my $user (sort keys %{ $importers{$path} // {} }) {
      next if $seen->{$user}++;
      push @users, $user =~ m{(^|/)index\.[a-z]+$} && $passes_on{$user}{$path} ? find_importers($user, $seen) : $user;
    }
    return @users;
  }

  my %FAMILY = (rb => qr/\.(?:rb|rake|erb|haml|slim|jbuilder|arb)$/, rake => qr/\.(?:rb|rake)$/);
  sub find_namers {
    my ($path) = @_;
    my ($ending) = $path =~ /\.(\w+)$/;
    my $text = get_text($path);
    my @names = $text =~ /^\s*(?:(?:export|public|final|abstract|open|data)\s+)*(?:class|struct|trait|interface|type)\s+(?:\w+::)*([A-Z]\w*)/mg;
    # A file with no class is known by its innermost module; the outer ones are shared folders of names.
    @names = (($text =~ /^\s*module\s+(?:\w+::)*([A-Z]\w*)/mg)[-1]) if !@names && $text =~ /^\s*module\s/m;
    if ($ending =~ /^(?:sh|bash)$/) { (my $file = $path) =~ s{.*/}{}; @names = ($file) }
    return unless @names;
    my $pattern = join "|", map { quotemeta } @names;
    my $family = $FAMILY{$ending} // qr/\.\Q$ending\E$/;
    return grep { $_ ne $path && $_ =~ $family && get_text($_) =~ /(?<![A-Za-z0-9_])(?:$pattern)(?![A-Za-z0-9_])/ } @files;
  }

  open(my $list, "<", $ENV{KC_CHANGED_FILE}) or die "list-uses.sh: cannot read the changed files\n";
  chomp(my @changed = <$list>);
  my %is_listed = map { $_ => 1 } @changed;
  my $number = 0;
  my %is_compared;
  for my $path (@changed) {
    printf "[%d] %s\n", ++$number, $path;
    my $other = find_other_version($path);
    if (defined $other && !$is_compared{ join "\0", sort $path, $other }++) { printf "[%d]   compare with the other version: %s\n", ++$number, $other }
    my @users;
    if ($path =~ $JS) { read_imports(); @users = find_importers($path, { $path => 1 }) }
    else { @users = find_namers($path) }
    for my $user (@users) {
      next if $user =~ $ENV{KC_TEST} || $is_listed{$user}++;
      printf "[%d]   uses it: %s\n", ++$number, $user;
    }
  }
  ' >> "$out"
echo "$(grep -c '^\[' "$out" || true) rows to try: $out"

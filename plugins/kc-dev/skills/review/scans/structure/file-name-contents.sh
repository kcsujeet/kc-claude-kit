#!/usr/bin/env bash
# A new or renamed file with a PascalCase name that does not declare it, such as `OrderGroups.tsx` holding only
# `getGroupProps`: the name promises something that is not there.
#
# Usage: file-name-contents.sh <diff-file|-> [repo-root]
# Reads each added or renamed code file from repo-root (default the current directory). The name counts as declared by
# a function, class, constant, type, interface, enum, struct or module of that name, or as the default export. Left
# alone: names with a dotted suffix (`OrderGroups.utils.tsx`), index files, tests and stories.
# Prints `path:1: <name> declares no <name>` per hit. Exits 0 with or without hits, 2 on a usage error.
set -euo pipefail

script_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../scripts/lib/diff-lines.sh
. "$script_dir/../../scripts/lib/diff-lines.sh"

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then kc_require_diff_arg "$(basename "$0")" "" " [repo-root]"; fi
kc_require_diff_arg "$(basename "$0")" "$1" " [repo-root]"
repo_root=${2:-.}

# The diff is read twice, and - can be read only once.
work_dir=$(kc_make_work_dir "$1")
trap 'rm -rf "$work_dir"' EXIT
cat -- "$1" > "$work_dir/diff"

{ kc_added_files "$work_dir/diff"; sed -n 's/^rename to //p' "$work_dir/diff"; } | KC_CODE="$KC_CODE_PATHS|\.(vue|svelte)$" KC_TEST="$KC_TEST_PATHS|\.stories\." KC_ROOT=$repo_root perl -ne '
  chomp;
  next unless $_ =~ $ENV{KC_CODE} && $_ !~ $ENV{KC_TEST};
  my $path = $_;
  my ($name) = $path =~ m{([^/]+)\.[^./]+$};
  next unless $name && $name =~ /^[A-Z][A-Za-z0-9]*$/ && $name =~ /[a-z]/;
  open(my $file, "<", "$ENV{KC_ROOT}/$path") or next;
  my $text = do { local $/; <$file> // "" };
  my $declares_it = $text =~ /\b(?:function\s*\*?|class|const|let|var|type|interface|enum|module|struct|protocol|record|object|trait|actor)\s+(?:\w+(?:::|\.))*\Q$name\E\b/;
  my $exports_it = $text =~ /\bexport\s+default\s+\Q$name\E\b|\bas\s+\Q$name\E\b|\bexport\s*\{\s*\Q$name\E\b/;
  # A default export with no name of its own takes the file\x27s, a wrapped component included.
  my $has_unnamed_default = $text =~ /^export\s+default\s+(?:async\s+)?(?:function\s*\(|class\s*(?:extends\b|\{)|memo\b|forwardRef\b|styled\b|\(|\{)/m;
  next if $declares_it || $exports_it || $has_unnamed_default;
  print "$path:1: $name declares no $name\n";
'

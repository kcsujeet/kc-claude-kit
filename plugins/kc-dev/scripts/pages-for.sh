#!/usr/bin/env bash
# Prints the rules pages (rules/*.md) for a file, one path per line. A page's frontmatter says which files it is for:
#   paths:     glob patterns, one per line, matched against the path inside the repo (`*` also crosses
#              folders, and a pattern may hold {a,b} groups)
#   contains:  optional extended regex; a file matched by paths gets the page only when its text matches
#   also:      optional patterns like those of paths, whose files get the page whatever they contain
#
# Usage: pages-for.sh <file>   (prints nothing for installed or built code, or when no page is for the file)
set -u

file_path=${1:?usage: pages-for.sh <file>}
rules_dir=$(cd "$(dirname "$0")/../rules" && pwd) || exit 1
case "$file_path" in /*) ;; *) file_path=$PWD/$file_path ;; esac

# The path inside the repo, so a folder above it (~/api/shop) never picks a page or skips the file. A
# submodule's path starts at the repo that holds it.
repo_path=$file_path
if repo_folders=$(git -C "$(dirname "$file_path")" rev-parse --show-prefix --show-superproject-working-tree 2>/dev/null); then
  { IFS= read -r folder_in_repo; IFS= read -r outer_repo; } <<< "$repo_folders"
  if [ -n "$outer_repo" ]; then repo_path=${file_path#"$outer_repo"}; else repo_path="/$folder_in_repo$(basename "$file_path")"; fi
fi
# Installed and built code gets no page, except a vendor folder inside an app/ folder: that one is the app's own.
case "$repo_path" in
  */app/vendor/* | */app/*/vendor/*) ;;
  */node_modules/* | */vendor/* | */dist/* | *.min.js) exit 0 ;;
esac
case "$file_path" in */.git/*) exit 0 ;; esac

# One line per page and pattern: <page> US <pattern> US <contains regex or nothing>.
list_page_patterns() {
  awk '
    FNR == 1 { print_page_patterns(); page = FILENAME; contains = ""; count = 0; in_front = 1; list = ""; next }
    !in_front { next }
    $0 == "---" { in_front = 0; next }
    /^contains: / { contains = substr($0, 11); next }
    /^(paths|also):$/ { list = $0; next }
    /^  - "/ { line = $0; sub(/^  - "/, "", line); sub(/"$/, "", line); add_patterns(line) }
    function add_patterns(glob,   open_at, close_at, options, total, i) {
      gsub(/\/\*\*\//, "/*", glob) # "a/**/b" also matches "a/b"
      open_at = index(glob, "{"); close_at = index(glob, "}")
      if (!open_at) { patterns[++count] = glob; needs_text[count] = (list == "paths:"); return }
      total = split(substr(glob, open_at + 1, close_at - open_at - 1), options, ",")
      for (i = 1; i <= total; i++)
        add_patterns(substr(glob, 1, open_at - 1) options[i] substr(glob, close_at + 1))
    }
    function print_page_patterns(   i) { for (i = 1; i <= count; i++) printf "%s\037%s\037%s\n", page, patterns[i], (needs_text[i] ? contains : "") }
    END { print_page_patterns() }
  ' "$rules_dir"/*.md
}

given_page=""
while IFS=$'\x1f' read -r page pattern contains; do
  [ "$page" != "$given_page" ] || continue
  # shellcheck disable=SC2053 # the pattern is a glob on purpose
  [[ "$repo_path" == $pattern ]] || continue
  [ -z "$contains" ] || grep -qE -- "$contains" "$file_path" 2>/dev/null || continue
  echo "$page"
  given_page=$page
done < <(list_page_patterns)

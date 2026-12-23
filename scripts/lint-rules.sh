#!/usr/bin/env bash
# Finds names and links in the kit's text that point at nothing, misnamed skills, and one shell mistake, so drift fails CI.
# Run from the repo root (CI does, on every PR). Checks the tracked Markdown and shell files,
# leaving out evals/ fixtures and every CHANGELOG.md, whose history may name what no longer exists:
#
#   1. Every script named in backticks (`load-rules.sh`) exists in the repo.
#   2. Every relative Markdown link `](path)` and backticked `docs/....md` path in README.md,
#      CLAUDE.md, docs/*.md and plugins/**/*.md resolves to a file (anchors after `#` are ignored,
#      http and mailto links and `<placeholder>` targets skipped; plugin text may name docs paths
#      of the repos that install it, so the backticked form is checked outside plugins/ only).
#   3. A shell file with pipefail pipes no printf or echo into `grep -q`: grep stops reading at its first
#      match, the writer then dies of a broken pipe, and pipefail fails the pipeline that matched. It
#      flakes only once the text outgrows the pipe buffer, so CI sees it and a laptop does not. Use a
#      here-string: `grep -q "$pattern" <<< "$text"`.
#   4. A skill's `name:` is its folder's name and an agent's is its file's, so the name others call it
#      by finds it.
#
# Prints one line per problem and exits 1 when there is any, 0 otherwise.
set -euo pipefail

problems=0
report() {
  echo "$1"
  problems=$((problems + 1))
}

work_file=$(mktemp)
trap 'rm -f "$work_file"' EXIT

markdown_files=$(git ls-files '*.md' | grep -vE '(^|/)evals/|(^|/)CHANGELOG\.md$' || true)
shell_files=$(git ls-files '*.sh' | grep -vE '(^|/)evals/' || true)

# 1. Scripts named in backticks that don't exist.
script_names=$(git ls-files '*.sh' | sed 's#.*/##' | sort -u)
# shellcheck disable=SC2086,SC2013,SC2016  # the backtick is literal Markdown
for named_script in $(grep -ohE '`[^`]*\.sh' $markdown_files 2>/dev/null | grep -oE '[A-Za-z0-9_.-]+\.sh$' | sort -u); do
  if ! grep -qxF "$named_script" <<< "$script_names"; then
    first_use=$(grep -lF "$named_script" $markdown_files | head -n 1)
    report "$first_use: names $named_script, which is not in the repo"
  fi
done

# 2. Links and docs paths that resolve to no file.
link_files=$(printf '%s\n' "$markdown_files" | grep -E '^(README\.md|CLAUDE\.md|docs/[^/]+\.md|plugins/.*\.md)$' || true)
while IFS= read -r file; do
  [ -n "$file" ] || continue
  base_dir=$(dirname "$file")
  # shellcheck disable=SC2016  # the backtick is literal Markdown
  { grep -oE '\]\([^) ]+\)' "$file" | sed -E 's/^\]\((.*)\)$/link \1/' || true
    # Plugin text names docs in the repos that install it, so only the repo's own Markdown is held to this.
    case "$file" in plugins/*) ;; *) grep -oE '`docs/[A-Za-z0-9_./-]+\.md[^`]*`' "$file" | sed -E 's/^`(.*)`$/docs \1/' || true ;; esac; } |
    while read -r kind target; do
      case "$target" in http://* | https://* | mailto:* | '#'* | *'<'*) continue ;; esac
      target=${target%%#*}
      [ -n "$target" ] || continue
      if [ "$kind" = docs ]; then
        resolved=$target
      else
        case "$target" in /*) resolved=${target#/} ;; *) resolved="$base_dir/$target" ;; esac
      fi
      [ -e "$resolved" ] || echo "$file: links to $target, which is not in the repo"
    done
done <<< "$link_files" > "$work_file"
while IFS= read -r line; do
  [ -n "$line" ] && report "$line"
done < "$work_file"

# 3. printf or echo piped into grep -q under pipefail.
while IFS= read -r shell_file; do
  if [ -z "$shell_file" ] || ! grep -q 'pipefail' "$shell_file"; then continue; fi
  while IFS= read -r hit; do
    [ -n "$hit" ] && report "$shell_file:${hit%%:*}: pipes printf or echo into grep -q under pipefail, which flakes on a broken pipe; use grep -q ... <<< \"\$text\""
  done < <(grep -nE '(^|[^A-Za-z0-9_])(printf|echo)[[:space:]][^|]*\|[[:space:]]*grep[[:space:]]+(-[A-Za-z]+[[:space:]]+)*-[A-Za-z]*q' "$shell_file" | grep -vE '^[0-9]+:[[:space:]]*#' || true)
done <<< "$shell_files"

# 4. Skill and agent names.
while IFS= read -r file; do
  case "$file" in
    plugins/*/skills/*/SKILL.md) expected=$(basename "$(dirname "$file")") place=folder ;;
    plugins/*/agents/*.md) expected=$(basename "$file" .md) place=file ;;
    *) continue ;;
  esac
  name=$(sed -nE '2,/^---$/s/^name:[[:space:]]*["'\'']?([^"'\'']*)["'\'']?[[:space:]]*$/\1/p' "$file" | head -n 1)
  [ "$name" = "$expected" ] || report "$file: is named '$name', not '$expected' as its $place"
done <<< "$markdown_files"

if [ "$problems" -gt 0 ]; then
  echo "$problems problem(s)" >&2
  exit 1
fi
echo "rules lint: clean"

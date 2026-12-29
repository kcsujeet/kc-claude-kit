# shellcheck shell=bash
# Shared diff reading for the scans. Sourced, never executed.
#
# A scan reads a unified diff (`git diff` output, or `-` for stdin), looks only
# at the lines the diff adds, and prints one `path:line: text` hit per line,
# where `line` is the line number on the new side of the diff.
#
# Portable to bash 3.2, BSD awk and GNU awk. Regexes are POSIX EREs evaluated by
# awk, so `\b` and other GNU-only escapes are not available: spell a word
# boundary as `(^|[^A-Za-z0-9_$])`.

# Paths of source files in the languages the conventions cover, shell scripts included.
# shellcheck disable=SC2034  # read by the scripts that source this file
KC_CODE_PATHS='\.(sh|bash|js|jsx|ts|tsx|mjs|cjs|rb|py|swift|go|java|kt|php|cs|rs)$'
# Paths of test files: *.test.* and *.spec.* (JavaScript, TypeScript), *_test.* and *_spec.* (Go,
# Ruby), test_*.py, and anything under a test, tests, spec, __tests__, __mocks__ or e2e directory.
# shellcheck disable=SC2034  # read by the scripts that source this file
KC_TEST_PATHS='(\.(test|spec)\.[A-Za-z0-9]+$|_(test|spec)\.[A-Za-z0-9]+$|(^|/)test_[^/]*\.py$|(^|/)(test|tests|spec|__tests__|__mocks__|e2e)/)'

# The endings tried, after the bare path, to find the file a relative import names (a space between each).
# shellcheck disable=SC2034  # read by the scripts that source this file
KC_MODULE_SUFFIXES=".ts .tsx .js .jsx .mjs .cjs .vue .svelte .rb .py /index.ts /index.tsx /index.js /index.jsx"

# Prints a new scratch folder for a scan. A sandboxed shell can lose TMPDIR and be denied the
# system temp folder while the folder holding the diff under review stays writable, so the folder
# is made beside <diff-file> when the system one fails (never for `-`, which has no folder).
# Usage: work_dir=$(kc_make_work_dir <diff-file|->)
kc_make_work_dir() {
  local diff_arg=$1
  mktemp -d 2>/dev/null && return 0
  if [ "$diff_arg" != - ]; then
    mktemp -d "$(dirname "$diff_arg")/kc-scan.XXXXXX" && return 0
  fi
  echo "cannot make a scratch folder: the system temp folder is not writable, nor is the folder of $diff_arg" >&2
  return 1
}

# Exits 2 with a usage line unless $1 is a readable file or `-`.
kc_require_diff_arg() {
  local script_name=$1
  local diff_arg=${2:-}
  local extra_usage=${3:-}
  if [ -z "$diff_arg" ]; then
    echo "usage: $script_name <diff-file|->$extra_usage" >&2
    exit 2
  fi
  if [ "$diff_arg" != "-" ] && [ ! -r "$diff_arg" ]; then
    echo "$script_name: cannot read diff file: $diff_arg" >&2
    exit 2
  fi
}

# Prints every added line as `path<TAB>new-line-number<TAB>text`.
# Hunk bodies are read by their line counts, so an added line whose own text
# starts with `++` or `--` is never mistaken for a file header.
# An added line that matches a line the same change block removes, apart from a trailing comma or trailing
# whitespace (a comma added after an old key, a stray space dropped), is the old line unchanged and is not
# printed: a check reading the diff must not re-flag a line the author did not write. A line whose text
# changed as well still prints.
kc_added_lines() {
  awk '
    function reset_hunk() { old_left = 0; new_left = 0; split("", removed) }
    function get_same_line_key(text) { sub(/[ \t]+$/, "", text); sub(/,$/, "", text); sub(/[ \t]+$/, "", text); return text }
    BEGIN { path = ""; reset_hunk() }
    old_left > 0 || new_left > 0 {
      marker = substr($0, 1, 1)
      if (marker == "+") {
        key = get_same_line_key(substr($0, 2))
        if (removed[key] > 0) removed[key]--
        else if (path != "") printf "%s\t%d\t%s\n", path, new_line, substr($0, 2)
        new_line++; new_left--
      } else if (marker == "-") {
        removed[get_same_line_key(substr($0, 2))]++
        old_left--
      } else if (marker == "\\") {
        # "\ No newline at end of file" belongs to neither side.
      } else {
        new_line++; new_left--; old_left--
        split("", removed)
      }
      next
    }
    /^diff --git / { path = ""; next }
    /^\+\+\+ / {
      target = substr($0, 5)
      sub(/\t.*$/, "", target)
      if (target == "/dev/null") { path = ""; next }
      sub(/^b\//, "", target)
      path = target
      next
    }
    /^@@ / {
      header = $0
      sub(/^@@ -/, "", header)
      old_spec = header; sub(/ .*$/, "", old_spec)
      new_spec = header; sub(/^[^ ]* \+/, "", new_spec); sub(/ .*$/, "", new_spec)
      old_left = (index(old_spec, ",") > 0) ? substr(old_spec, index(old_spec, ",") + 1) + 0 : 1
      new_start = (index(new_spec, ",") > 0) ? substr(new_spec, 1, index(new_spec, ",") - 1) + 0 : new_spec + 0
      new_left = (index(new_spec, ",") > 0) ? substr(new_spec, index(new_spec, ",") + 1) + 0 : 1
      new_line = new_start
      next
    }
  ' "$1"
}

# Prints every line the diff removes or adds, a deleted file's too, as `path<TAB><- or +><TAB>text`, for a scan
# that weighs what went against what came. Hunk bodies are read by their line counts, as in kc_added_lines.
kc_changed_lines() {
  awk '
    function get_count(range, parts) { return split(range, parts, ",") > 1 ? parts[2] + 0 : 1 }
    function get_path(header) { sub(/^(---|\+\+\+) /, "", header); sub(/\t.*$/, "", header); sub(/^[ab]\//, "", header); return header }
    old_left > 0 || new_left > 0 {
      marker = substr($0, 1, 1)
      if (marker == "\\") next
      if (marker != "+") old_left--
      if (marker != "-") new_left--
      if (marker == "+" || marker == "-") print path "\t" marker "\t" substr($0, 2)
      next
    }
    /^--- / { path = get_path($0); next }
    /^\+\+\+ / { if (get_path($0) != "/dev/null") path = get_path($0); next }
    /^@@ / { old_left = get_count($2); new_left = get_count($3) }
  ' "$1"
}

# Prints every line of the new side the diff shows as `path<TAB>line<TAB><+ or space><TAB>text`, the unchanged ones
# around a change included, for a scan that has to know what stands between two added lines.
kc_shown_lines() {
  awk '
    function get_count(range, parts) { return split(range, parts, ",") > 1 ? parts[2] + 0 : 1 }
    old_left > 0 || new_left > 0 {
      marker = substr($0, 1, 1)
      if (marker == "\\") next
      if (marker != "+") old_left--
      if (marker == "-") next
      new_left--
      if (path != "") printf "%s\t%d\t%s\t%s\n", path, line, (marker == "+" ? "+" : " "), substr($0, 2)
      line++
      next
    }
    /^\+\+\+ / { path = substr($0, 5); sub(/\t.*$/, "", path); sub(/^b\//, "", path); if (path == "/dev/null") path = ""; next }
    /^@@ / { old_left = get_count($2); new_left = get_count($3); line = substr($3, 2) + 0 }
  ' "$1"
}

# Prints the new-side path of every file the diff creates (old side /dev/null).
kc_added_files() {
  awk '
    /^diff --git / { from_null = 0; next }
    /^--- \/dev\/null/ { from_null = 1; next }
    /^\+\+\+ / {
      target = substr($0, 5)
      sub(/\t.*$/, "", target)
      sub(/^b\//, "", target)
      if (from_null && target != "/dev/null") print target
      from_null = 0
    }
  ' "$1"
}

# Prints the new-side path of every file the diff touches, excluding deletions.
kc_changed_files() {
  awk '
    /^\+\+\+ / {
      target = substr($0, 5)
      sub(/\t.*$/, "", target)
      if (target == "/dev/null") next
      sub(/^b\//, "", target)
      print target
    }
  ' "$1" | sort -u
}

# kc_scan <diff> <include-ERE> [exclude-ERE] [path-ERE]
# Prints `path:line: text` for each added line matching include-ERE, not matching
# exclude-ERE (when given), in a file whose path matches path-ERE (when given).
kc_scan() {
  local diff_file=$1
  kc_added_lines "$diff_file" |
    KC_INCLUDE=$2 KC_EXCLUDE=${3:-} KC_PATHS=${4:-} awk -F '\t' '
      {
        text = $0
        sub(/^[^\t]*\t[^\t]*\t/, "", text)
        if (ENVIRON["KC_PATHS"] != "" && $1 !~ ENVIRON["KC_PATHS"]) next
        if (text !~ ENVIRON["KC_INCLUDE"]) next
        if (ENVIRON["KC_EXCLUDE"] != "" && text ~ ENVIRON["KC_EXCLUDE"]) next
        printf "%s:%s: %s\n", $1, $2, text
      }
    '
}

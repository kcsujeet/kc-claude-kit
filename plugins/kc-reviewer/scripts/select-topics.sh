#!/usr/bin/env bash
# Step 2 of kc-reviewer:code-review: decides which phase-1 topics a diff needs, from its
# changed files and added lines, so no topic runs on a diff it has nothing to
# grade (a React topic on a Ruby-only change) and none is left out by judgment.
#
# Usage: select-topics.sh [--later-round] <diff-file> <changed-files> [<repo-root>]
#
#   --later-round    The diff is a later round's delta (the fixes since the round before), not the
#                    whole change. The always-run topics then run when the delta touches their topic,
#                    since the lines an earlier round passed are not read again: a delta whose
#                    changed files are all tests runs only the testing topic (the code under test is
#                    unchanged, so correctness has nothing new to grade; testing owns whether an
#                    assertion is exact); a delta whose every added line is a rename (see
#                    rename-only-lines.sh) and whose removed lines are the same count runs only the
#                    naming topic; any other delta runs the topics round 1 runs. The trigger topics
#                    (datetime, react, rails, i18n, security, performance, type-safety, error-handling,
#                    dependencies, project-conventions) pick themselves
#                    by their own triggers in every round. A `round:` line says which case applied.
#                    Without the flag (round 1) nothing changes.
#
#   <diff-file>      The unified diff (gather-review.sh's review.diff).
#   <changed-files>  One path per line (gather-review.sh's changed-files.txt).
#   <repo-root>      Where the changed files and the review guidance files (review-guides.sh)
#                    are read (default: the current directory).
#
# Prints `TOPICS=<topic>,<topic>,...` (the ones to dispatch, in table order), then
# one line per topic: `<topic>: run (<why>)` or `<topic>: N/A (<why>)`. naming,
# clarity, structure, simplicity, testing and correctness always run (round 1); the
# verification record is phase 2 and always runs, so it is not listed.
#
# Then `WALK=required` or `WALK=not-required` and a `walk: <why>` line. Required when the diff
# changes any non-test source file (KC_RISK_TEST_PATHS and KC_RISK_SOURCE_PATHS from
# lib/risk-paths.sh; docs, lockfiles, locale and config-only diffs are not-required): the review
# then walks every behaviour the diff changes on its QA surface (browser, API, terminal, unit) before its
# verdict. The stronger form is a changed file path a signed-out visitor reaches (the same path
# test pass-size.sh makes: built-in patterns plus the repo's .claude/public-paths.txt): the walk
# is then as every audience that can reach it, signed out included. When required, one
# `walk-item: <path> surface: <browser|api|terminal|unit>` line per changed non-test source file follows (lib/qa-surface.sh; a repo overrides it in .claude/qa-surfaces.txt), so a receipt can be counted
# against them. A walk-item whose added lines vary along a dimension a walk must cover
# (viewport: layout styling; locale; print or PDF; data size: a list or table; exits: a form,
# dialog, drawer or confirmation, or a save it sends; entry: a value read from a selection, route or
# context; in-flight: a write or request; first-use: a list or a read of the latest, previous or first) also gets a
# `walk-dimension: <path>: <dimension>` line: check-walk-receipt.sh then wants the states field to
# cover that dimension.
#
# Exits 0 on success, 2 on a usage error or a missing input file.
set -euo pipefail

script_name=$(basename "$0")
usage() {
  echo "usage: $script_name [--later-round] <diff-file> <changed-files> [<repo-root>]" >&2
  exit 2
}
is_later_round=false
if [ "${1:-}" = --later-round ]; then
  is_later_round=true
  shift
fi
[ "$#" -ge 2 ] && [ "$#" -le 3 ] || usage
diff_file=$1
changed_files=$2
repo_root=${3:-.}
[ -f "$diff_file" ] || { echo "$script_name: no such diff: $diff_file" >&2; exit 2; }
[ -f "$changed_files" ] || { echo "$script_name: no such file list: $changed_files" >&2; exit 2; }

plugin_root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=lib/risk-paths.sh
. "$plugin_root/scripts/lib/risk-paths.sh"
# shellcheck source=lib/qa-surface.sh
. "$plugin_root/scripts/lib/qa-surface.sh"

# shellcheck source=lib/kit-path.sh
. "$plugin_root/scripts/lib/kit-path.sh"
handbook_root=$(kit_plugin_root kc-handbook || true)
pattern_lib=$handbook_root/scripts/lib/request-surface-pattern.sh
[ -f "$pattern_lib" ] || { echo "$script_name: kc-handbook (scripts/lib/request-surface-pattern.sh) not found beside $plugin_root" >&2; exit 2; }
# shellcheck source=/dev/null
. "$pattern_lib"

# Not code: prose, data, lockfiles, images, locale files and test fixture folders. No trigger reads
# their added lines, and security and performance run on any added line outside them. A CI workflow
# is code (it runs), so .github/workflows/ is kept. Any other path, an unknown extension included,
# is code: a trigger that cannot tell fails safe and runs.
fixture_paths='(^|/)tests?/(sweeps|lookups)/[^/]+/repo/|(^|/)(tests?|spec)/(.*/)?(fixtures|__fixtures__|testdata)/'
not_code_paths="\\.(md|markdown|txt|json|ya?ml|csv|png|jpe?g|gif|svg|webp|ico|bmp|avif|lock|lockb)\$|(^|/)(package-lock\\.json|npm-shrinkwrap\\.json|pnpm-lock\\.yaml|yarn\\.lock|Gemfile\\.lock|Cargo\\.lock|poetry\\.lock|composer\\.lock|go\\.sum|Package\\.resolved|Podfile\\.lock|uv\\.lock)\$|$fixture_paths|$KC_RISK_LOCALE_PATHS"
code_kept_paths='(^|/)\.github/workflows/'

# Prints `<path><TAB><line>` for each added line of a code file (not on the not-code list above), with
# the body of each shell heredoc dropped: a heredoc in a .sh file is fixture text (a diff, a source file
# a test writes), not code the script runs.
list_added_code_lines() {
  KC_NOT_CODE=$not_code_paths KC_KEPT=$code_kept_paths awk '
    /^\+\+\+ / {
      path = substr($0, 5); sub(/^b\//, "", path)
      is_code = (path != "/dev/null" && (path !~ ENVIRON["KC_NOT_CODE"] || path ~ ENVIRON["KC_KEPT"]))
      is_shell = (path ~ /\.(sh|bash|zsh|bats)$/)
      heredoc_end = ""
      next
    }
    /^@@/ { heredoc_end = ""; next }
    /^[ +]/ {
      line = substr($0, 2)
      if (is_shell && heredoc_end != "") {
        closing = line
        if (strips_tabs) sub(/^\t+/, "", closing)
        if (closing == heredoc_end) heredoc_end = ""
        next
      }
      if (is_shell && line !~ /\(\(|\$\[/ && match(line, /<<-?[[:space:]]*[\x27"]?[A-Za-z_][A-Za-z0-9_]*[\x27"]?/) && substr(line, RSTART - 1, 1) != "<") {
        heredoc_end = substr(line, RSTART, RLENGTH)
        strips_tabs = (heredoc_end ~ /^<<-/)
        sub(/^<<-?[[:space:]]*/, "", heredoc_end); gsub(/[\x27"]/, "", heredoc_end)
      }
      if (substr($0, 1, 1) == "+" && is_code) print path "\t" line
    }' "$diff_file"
}
added_code_lines=$(list_added_code_lines)

# get_code_lines_of [<path-ERE>] [<excluded path-ERE>]: the added code lines (without their path) of files
# matching <path-ERE> (default: every code file) and not <excluded path-ERE>.
get_code_lines_of() {
  printf '%s\n' "$added_code_lines" | KC_ONLY=${1:-} KC_NOT=${2:-} awk -F '\t' '
    NF >= 2 && (ENVIRON["KC_ONLY"] == "" || $1 ~ ENVIRON["KC_ONLY"]) && (ENVIRON["KC_NOT"] == "" || $1 !~ ENVIRON["KC_NOT"]) {
      sub(/^[^\t]*\t/, ""); print
    }'
}

# The added code lines, tests included.
added_lines=$(get_code_lines_of)

# Added lines of non-test source files, for the checks that read code and not prose.
added_source=$(get_code_lines_of "$KC_RISK_SOURCE_PATHS" "$KC_RISK_TEST_PATHS")

# The first non-test file with an added code line, or nothing: security and performance run on it.
first_code_path=$(printf '%s\n' "$added_code_lines" | cut -f1 | grep -vE "$KC_RISK_TEST_PATHS" | grep . | head -n 1 || true)

# Prints `<path><TAB><dimension>` for each dimension the added lines of a UI file vary along:
# viewport (size, position, spacing or font style), locale, print, data-size (lists, tables) and
# exits (a form, dialog, drawer or confirmation, or a save it sends: every way out is walked), entry (a
# value read from a selection, route or context: every context the screen opens from), in-flight (a write
# or request: the view closing before it ends, a second click) and first-use (a list or a read of the
# latest, previous or first: the first time, with no history).
list_walk_dimensions() {
  awk '
    function add_walk_dimension(dimension) { seen[path "\t" dimension] = 1 }
    /^\+\+\+ / {
      path = substr($0, 5); sub(/^b\//, "", path)
      is_ui_file = (path ~ /\.(jsx|tsx|js|ts|mjs|vue|svelte|html|erb|haml|css|scss|less)$/)
      is_list_ui_file = (path ~ /\.(jsx|tsx|vue|svelte|html|erb|haml)$/)
      next
    }
    /^\+/ && is_ui_file {
      line = substr($0, 2)
      has_size_style_key = (line ~ /(^|[^A-Za-z0-9_-])(width|height|(min|max)-?[Ww]idth|(min|max)-?[Hh]eight|position|top|left|right|bottom|inset|font-?[Ss]ize|transform|flex|gap|display|overflow|z-?[Ii]ndex|aspect-?[Rr]atio|(padding|margin|inset|grid|flex)([A-Z][A-Za-z]*|-[a-z-]+)|p[trblxy]|m[trblxy])\x27?"?[[:space:]]*:/)
      has_class_list = (line ~ /(className|class)[ =]/)
      has_utility_class = (line ~ /(^|[ "\x27`])(w|h|min-w|max-w|min-h|max-h|p[trblxy]?|m[trblxy]?|inset|top|left|right|bottom|gap|text-(xs|sm|base|lg|[0-9]?xl)|translate-[xy])-[^ "\x27`]+|(^|[ "\x27`])(absolute|relative|fixed|sticky)([ "\x27`]|$)/)
      has_utility_class_list = (has_class_list && has_utility_class)
      if (has_size_style_key || has_utility_class_list) add_walk_dimension("viewport")
      if (line ~ /(useTranslations?|i18n|I18n|Intl\.|toLocale[A-Za-z]*\(|(^|[^A-Za-z0-9_])t\(["\x27`]|translate\(|formatDate|formatCurrency|formatNumber|FormattedMessage)/) add_walk_dimension("locale")
      if (tolower(line) ~ /@media[[:space:]]+print|window\.print|@page|page-break|break-(before|after|inside)|print-color-adjust|pdf/) add_walk_dimension("print")
      has_list_markup = (is_list_ui_file && line ~ /(\.map\(|v-for|<table|<ul|<ol|[Pp]aginat|\.each[[:space:](]|\.slice\()/)
      has_export = (line ~ /[Ee]xport[A-Z(]/ || tolower(line) ~ /(csv|xlsx)/)
      if (has_list_markup || has_export) add_walk_dimension("data-size")
      has_form_or_dialog = (is_list_ui_file && line ~ /(onSubmit|handleSubmit|<form[[:space:]>]|[Dd]ialog|[Mm]odal|[Dd]rawer|[Cc]onfirm(ation)?[A-Z(]|onCancel|onClose)/)
      has_save_call_name = (line ~ /(mutateAsync|mutate|save[A-Za-z]*|submit[A-Za-z]*)\(/)
      has_save_outcome_handler = (line ~ /(await|onSuccess|onError|then\()/)
      has_save_call = (has_save_call_name && has_save_outcome_handler)
      if (has_form_or_dialog || has_save_call) add_walk_dimension("exits")
      if (line ~ /(useParams|useSearchParams|usePathname|useContext|useSelector|useStore)\(|router\.query|(^|[^A-Za-z0-9_])(selected|current|active)[A-Z][A-Za-z0-9_]*/) add_walk_dimension("entry")
      if (has_save_call_name || line ~ /(fetch|axios[A-Za-z.]*|upload[A-Za-z]*|send[A-Z][A-Za-z]*)\(/) add_walk_dimension("in-flight")
      if (has_list_markup || line ~ /(^|[^A-Za-z0-9_])(latest|previous|prev|last|first|recent|history|existing)[A-Z][A-Za-z0-9_]*|\.at\(-1\)|length - 1|\[0\]|\.slice\(-1/) add_walk_dimension("first-use")
    }
    END { for (key in seen) print key }
  ' "$1"
}

# Prints the first changed path matching an extended regex, or nothing.
first_changed_path() {
  grep -E "$1" "$changed_files" | head -n 1 || true
}

# first_added_line <regex> [<lines>]: the first of <lines> (default: every added line) matching an
# extended regex, trimmed, or nothing. Pass "$added_source" to read code and not prose.
first_added_line() {
  printf '%s\n' "${2-$added_lines}" | grep -E "$1" | head -n 1 | sed -E 's/^[[:space:]]+//' | cut -c1-"$KC_SNIPPET_WIDTH" || true
}

# True when any package.json in the repo depends on React, so a `use…` function there is a React
# hook rather than, say, a Vue composable.
repo_uses_react() {
  local manifest
  while IFS= read -r manifest; do
    grep -qE '"react"[[:space:]]*:' "$repo_root/$manifest" && return 0
  done < <(cd "$repo_root" && { git ls-files '*package.json' 2>/dev/null || find . -name package.json -not -path '*/node_modules/*' | sed 's#^\./##'; })
  return 1
}

# Prints the first changed JS or TS file that is React code, with why, or nothing: it imports
# React or a React library (react-*, @tanstack/react-*, @scope/react*, next/*), or, in a repo
# that depends on React, defines a hook (a `use…` function), which may call only other hooks.
first_react_module() {
  local source_path uses_react=unknown
  while IFS= read -r source_path; do
    case "$source_path" in
      *.js | *.jsx | *.ts | *.tsx | *.mjs | *.cjs) ;;
      *) continue ;;
    esac
    [ -f "$repo_root/$source_path" ] || continue
    if grep -qE "(from|require\\()[[:space:]]*['\"](react|react-dom|react-[^'\"]+|@[^/'\"]+/react[^'\"]*|next/[^'\"]+)['\"]" "$repo_root/$source_path"; then
      printf '%s (imports React or a React library)\n' "$source_path"
      return
    fi
    if grep -qE "(function|const|let)[[:space:]]+use[A-Z][A-Za-z0-9_]*" "$repo_root/$source_path"; then
      [ "$uses_react" != unknown ] || { if repo_uses_react; then uses_react=yes; else uses_react=no; fi; }
      if [ "$uses_react" = yes ]; then
        printf '%s (defines a hook in a React repo)\n' "$source_path"
        return
      fi
    fi
  done < "$changed_files"
}

selected_topics=()
topic_lines=()

run_topic() {
  selected_topics+=("$1")
  topic_lines+=("$1: run ($2)")
}
skip_topic() {
  topic_lines+=("$1: N/A ($2)")
}

# Which always-run topics a later round's delta needs: every one (full), only testing (tests), or only
# naming (renames). Round 1 is always full.
delta_kind=full
delta_reason=""
if $is_later_round && [ -s "$changed_files" ]; then
  added_count=$(grep -E '^\+' "$diff_file" | grep -cvE '^\+\+\+ ' || true)
  removed_count=$(grep -E '^-' "$diff_file" | grep -cvE '^--- ' || true)
  renamed_count=$(bash "$plugin_root/scripts/rename-only-lines.sh" "$diff_file" | grep -c . || true)
  if [ "$added_count" -gt 0 ] && [ "$added_count" -eq "$removed_count" ] && [ "$added_count" -eq "$renamed_count" ]; then
    delta_kind=renames
    delta_reason="later round: every changed line is a rename"
  elif ! grep -qvE "$KC_RISK_TEST_PATHS" "$changed_files"; then
    delta_kind=tests
    delta_reason="later round: every changed file is a test"
  fi
fi

# run_always_topic <topic> <delta kind it runs for>: round 1 and a full delta run it; a delta of another kind skips it.
run_always_topic() {
  if [ "$delta_kind" = full ]; then
    run_topic "$1" "always"
  elif [ "$delta_kind" = "$2" ]; then
    run_topic "$1" "$delta_reason"
  else
    skip_topic "$1" "$delta_reason, nothing for $1 to grade"
  fi
}

run_always_topic naming renames
run_always_topic clarity none
run_always_topic structure none
run_always_topic simplicity none

date_pattern='\b(Date|DateTime|Time|Temporal|Timecop|moment|dayjs|luxon|strftime|strptime|iso8601|timezone|time_zone|getTime|toISOString|toLocaleDateString|toLocaleTimeString|toLocaleString|DateTimeFormat)\b|date-fns|\.(ago|from_now|since|until)\b|\b[0-9]+\.(seconds?|minutes?|hours?|days?|weeks?|months?|years?)\b'
date_hit=$(first_added_line "$date_pattern")
if [ -n "$date_hit" ]; then
  run_topic datetime "an added line has date or time code: $date_hit"
else
  skip_topic datetime "no added line has date or time code"
fi

react_hit=$(first_changed_path '\.(jsx|tsx)$')
[ -n "$react_hit" ] || react_hit=$(first_react_module)
if [ -n "$react_hit" ]; then
  run_topic react "$react_hit"
else
  skip_topic react "no .jsx or .tsx file, and no changed JS or TS file imports React or a React library or defines a hook"
fi

rails_hit=$(first_changed_path '\.(rb|rake|gemspec)$|(^|/)Gemfile(\.lock)?$|(^|/)db/')
if [ -n "$rails_hit" ]; then
  run_topic rails "$rails_hit"
else
  skip_topic rails "no Ruby, rake, Gemfile or db/ file changed"
fi

locale_hit=$(first_changed_path '(^|/)(locales?|i18n|translations)/|\.(po|pot|xlf|xliff|strings|arb)$')
# shellcheck disable=SC2016 # `$t(` is a literal call, not an expansion.
translation_call_pattern='(^|[^A-Za-z0-9_.$])t\(|\$t\(|useTranslations|I18n\.t\b|i18n\.t\b|i18next|formatMessage'
if [ -n "$locale_hit" ]; then
  run_topic i18n "$locale_hit"
else
  translation_hit=$(first_added_line "$translation_call_pattern")
  if [ -n "$translation_hit" ]; then
    run_topic i18n "an added line calls a translation: $translation_hit"
  else
    skip_topic i18n "no locale file changed and no added line calls a translation"
  fi
fi

run_always_topic testing tests
run_always_topic correctness none

# A request handler, or the code around one: request_surface_pattern is the pattern the security
# sweep (kc-handbook's request-surface.sh) matches request input with.
# Controllers, routes, API and route handlers, middleware, and auth, session, token and webhook code.
security_path_pattern='(^|/)(controllers?|routes?|routing|api|middleware|handlers?|endpoints?|webhooks?|callbacks?|policies|guards?)(/|\.[A-Za-z0-9]+$)|(^|/)[^/]*(_controller|[-_.]routes?|[-_.]middleware|[-_.]handler|[-_.]policy)\.[A-Za-z0-9]+$|(^|/)(routes|middleware|route)\.[A-Za-z0-9]+$|(^|/)[^/]*(auth|session|login|password|oauth|sso|jwt|webhook|permission|(access|api|refresh|bearer|csrf|id)[-_]?token)[^/]*\.(rb|erb|py|go|java|kt|php|cs|rs|js|jsx|ts|tsx|mjs|cjs|swift)$'
security_path=$(grep -vE "$KC_RISK_TEST_PATHS" "$changed_files" | grep -E '\.(sh|bash|js|jsx|ts|tsx|mjs|cjs|rb|erb|py|swift|go|java|kt|php|cs|rs)$' | grep -E "$security_path_pattern" | head -n 1 || true)
if [ -n "$security_path" ]; then
  run_topic security "$security_path"
else
  # shellcheck disable=SC2154 # request_surface_pattern comes from kc-handbook's request-surface-pattern.sh
  security_hit=$(first_added_line "$request_surface_pattern" "$added_source")
  if [ -n "$security_hit" ]; then
    run_topic security "an added line reads request input or declares a handler: $security_hit"
  elif [ "$delta_kind" = renames ] && [ -n "$first_code_path" ]; then
    skip_topic security "$delta_reason, no behaviour changed"
  elif [ -n "$first_code_path" ]; then
    run_topic security "$first_code_path adds code (any input it handles may be untrusted)"
  else
    skip_topic security "no non-test file adds code (prose, data, lockfiles, locale files and fixtures skip it)"
  fi
fi

if [ "$delta_kind" = renames ] && [ -n "$first_code_path" ]; then
  skip_topic performance "$delta_reason, no behaviour changed"
elif [ -n "$first_code_path" ]; then
  run_topic performance "$first_code_path adds code"
else
  skip_topic performance "no non-test file adds code (prose, data, lockfiles, locale files and fixtures skip it)"
fi

# Casts, `any`, non-null assertions and type-check suppressions, in typed files. The non-null `x!` is
# read only where `!` after a name means it (TypeScript, Swift, Kotlin, C#): elsewhere it is a bang
# method or a macro. Import lines (`import * as React`, `import { a as b }`) are not casts.
typed_paths='\.(ts|tsx|mts|cts|swift|kt|kts|cs|go|rs|java|py|pyi|rb)$'
non_null_paths='\.(ts|tsx|mts|cts|swift|kt|kts|cs)$'
import_line_pattern='^[[:space:]]*(import|export|from|use)[[:space:]]|\*[[:space:]]+as[[:space:]]'
cast_pattern='(^|[^A-Za-z0-9_])as[!?]?[[:space:]]+(const|any|unknown|never|string|number|boolean|object|[A-Z][A-Za-z0-9_.]*|[ui](8|16|32|64|128|size)|f(32|64))([^A-Za-z0-9_]|$)'
any_pattern='(:|<|\||,)[[:space:]]*any([^A-Za-z0-9_]|$)|any\[\]|interface\{\}'
suppression_pattern='@ts-(ignore|expect-error|nocheck)|eslint-disable|type:[[:space:]]*ignore|pyright:[[:space:]]*ignore|nolint|@Suppress(Warnings)?\(|#pragma warning disable|T\.(unsafe|cast|must|untyped)|steep:ignore|try!|\.unwrap\(\)|transmute|\.\([*A-Za-z][A-Za-z0-9_.*]*\)'
non_null_pattern='[A-Za-z0-9_)]!(!|\.|\)|,|;|$)'
type_hit=$(first_added_line "$cast_pattern|$any_pattern|$suppression_pattern" "$(get_code_lines_of "$typed_paths" | grep -vE "$import_line_pattern" || true)")
[ -n "$type_hit" ] || type_hit=$(first_added_line "$non_null_pattern" "$(get_code_lines_of "$non_null_paths")")
if [ -n "$type_hit" ]; then
  run_topic type-safety "an added line casts, uses any, asserts non-null or suppresses a type check: $type_hit"
else
  skip_topic type-safety "no added line in a typed file casts, uses any, asserts non-null or suppresses a type check"
fi

# Raising, rescuing, catching or logging an error, or returning one; comment lines are prose.
error_pattern='(^|[^A-Za-z0-9_.])(rescue|rescue_from|retry_on|discard_on|raise|catch|throw|throws|try|except|finally|ensure|panic|recover)([^A-Za-z0-9_]|$)|\.catch\(|Promise\.reject|Err\(|errors\.(New|Is|As|Wrap)|fmt\.Errorf|err[[:space:]]*!=[[:space:]]*nil|errors\.add|on[A-Z]?[Ee]rror|(console|logger|log|Logger)\.(error|warn)([^A-Za-z0-9_]|$)'
error_hit=$(first_added_line "$error_pattern" "$(printf '%s\n' "$added_lines" | grep -vE '^[[:space:]]*(#|//|/?\*)' || true)")
if [ -n "$error_hit" ]; then
  run_topic error-handling "an added line raises, rescues, catches, logs or returns an error: $error_hit"
else
  skip_topic error-handling "no added line raises, rescues, catches, logs or returns an error"
fi

dependency_path_pattern='(^|/)(package\.json|package-lock\.json|npm-shrinkwrap\.json|yarn\.lock|pnpm-lock\.yaml|pnpm-workspace\.yaml|bun\.lockb?|Gemfile|Gemfile\.lock|[^/]+\.gemspec|requirements[^/]*\.txt|pyproject\.toml|poetry\.lock|Pipfile(\.lock)?|uv\.lock|go\.mod|go\.sum|Cargo\.toml|Cargo\.lock|Package\.swift|Package\.resolved|Podfile(\.lock)?|[^/]+\.podspec|build\.gradle(\.kts)?|libs\.versions\.toml|pom\.xml|composer\.(json|lock)|mix\.(exs|lock))$'
dependency_hit=$(grep -E "$dependency_path_pattern" "$changed_files" | grep -vE "$fixture_paths" | head -n 1 || true)
if [ -n "$dependency_hit" ]; then
  run_topic dependencies "$dependency_hit"
else
  skip_topic dependencies "no package manifest or lockfile changed"
fi

review_guides=$(bash "$plugin_root/scripts/review-guides.sh" "$changed_files" "$repo_root" | paste -sd ' ' -)
if [ -n "$review_guides" ]; then
  run_topic project-conventions "the repo's review guidance applies: $review_guides"
else
  skip_topic project-conventions "the repo has no .claude/review-conventions.md, review.md or review-*.md over the changed files"
fi

topics_csv=$(IFS=,; printf '%s' "${selected_topics[*]}")
printf 'TOPICS=%s\n' "$topics_csv"
printf '%s\n' "${topic_lines[@]}"
case "$delta_kind" in
  renames) echo "round: later, renames only (naming runs; the other always-run topics are N/A)" ;;
  tests) echo "round: later, tests only (testing runs; the other always-run topics are N/A)" ;;
esac

walk_hit=$(kc_public_path_hit "$changed_files" "$repo_root")
[ -n "$walk_hit" ] || walk_hit=$(kc_public_inheritor_hit "$changed_files" "$repo_root")
walk_items=$(grep -vE "$KC_RISK_TEST_PATHS" "$changed_files" | grep -E "$KC_RISK_SOURCE_PATHS" || true)
if [ -n "$walk_hit" ]; then
  echo "WALK=required"
  echo "walk: public or guest path, walk it as every audience that can reach it, signed out included ($walk_hit)"
elif [ -n "$walk_items" ]; then
  echo "WALK=required"
  echo "walk: the diff changes source behaviour, walk each changed file's behaviour on the QA surface its walk-item line names"
else
  echo "WALK=not-required"
  echo "walk: no non-test source file in the diff"
fi
if [ -n "$walk_items" ]; then
  while IFS= read -r walk_path; do
    [ -n "$walk_path" ] || continue
    echo "walk-item: $walk_path surface: $(kc_get_qa_surface "$walk_path" "$repo_root")"
  done <<< "$walk_items"
  # The repo's own surfaces and their evidence kinds, so the receipt check needs no repo root; a
  # line it cannot use, and a change to the file, are named so neither passes unseen.
  kc_list_declared_surfaces "$repo_root" | while IFS= read -r declared_surface; do echo "walk-surface: $declared_surface"; done
  kc_list_walk_commands "$repo_root" | while IFS= read -r walk_command; do echo "walk-command: $walk_command"; done
  kc_get_qa_config_problems "$repo_root" | while IFS= read -r config_problem; do echo "walk-config: $config_problem"; done
  if grep -qxF .claude/qa-surfaces.txt "$changed_files"; then
    echo "walk-config-changed: .claude/qa-surfaces.txt: this change edits how changes are walked; name each changed line in the report"
  fi
  walk_dimensions=$(list_walk_dimensions "$diff_file")
  while IFS= read -r walk_path; do
    [ -n "$walk_path" ] || continue
    printf '%s\n' "$walk_dimensions" | awk -F '\t' -v path="$walk_path" '$1 == path { print $2 }' | sort |
      while IFS= read -r dimension; do echo "walk-dimension: $walk_path: $dimension"; done
  done <<< "$walk_items"
fi
true

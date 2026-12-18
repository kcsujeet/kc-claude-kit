# shellcheck shell=bash
# The QA surface of a changed file, and the evidence each surface's test needs, shared by
# select-topics.sh (which prints a surface per qa-item) and check-walk-receipt.sh (which accepts
# only that surface's evidence), so the two never disagree. Sourced, never executed.
#
# Surfaces: email (a mailer or mail template), migration (a schema migration or SQL file), mobile (an
# iOS or Android app file), browser (a UI file), api (a handler, route, serializer, public path),
# terminal (a shell script, bin/ or scripts/ file, task, job), unit (any other source). First match
# wins in that order, a UI folder (views, components, pages, templates) after api; so
# pages/api/orders.ts is api and src/pages/Cart.ts is browser. The script picks the surface, never
# whoever runs QA.
#
# A repo may add to it in optional .claude/qa-surfaces.txt (# comments), read before the built-in
# patterns: "surface <name> <evidence kind>..." declares a surface of its own (kinds: capture,
# request, curl, transcript), and "<glob> <surface>" sends matching repo-relative paths to a surface.
# "qa <surface> <command>" says how that surface is tested here (select-topics.sh prints it as a
# qa-command: line), so whoever runs QA uses it instead of guessing. The older keyword walk means the same.
# Its lines are the person's answers to "how is this kind of change checked here", saved so the
# question is asked once; a line naming no known surface is a problem the receipt check reports.

_qa_surface_lib_dir=$(dirname "${BASH_SOURCE[0]}")
# shellcheck source=risk-paths.sh
. "$_qa_surface_lib_dir/risk-paths.sh"

# The surface names, as an ERE alternation: the one list the classifier, the receipt parse and the
# override file all read.
KC_QA_SURFACES='email|migration|mobile|browser|api|terminal|unit'
# A surface name a repo may declare, and the evidence kinds a declaration may list.
KC_QA_SURFACE_NAME_PATTERN='[a-z][a-z0-9-]*'
KC_QA_EVIDENCE_KINDS='capture|request|curl|transcript'
KC_QA_EMAIL_PATHS='(^|/)(mailers?|mail|emails?)/|(^|/)[^/]*_mailer(/|\.[A-Za-z0-9]+$)|\.mjml$'
KC_QA_MIGRATION_PATHS='(^|/)(migrate|migrations?)/|\.sql$'
KC_QA_MOBILE_PATHS='(^|/)(ios|android)/|\.(swift|kt|dart)$'
KC_QA_BROWSER_FILES='\.(tsx|jsx|vue|svelte|html?|css|scss|erb|haml)$'
KC_QA_BROWSER_FOLDERS='(^|/)(views?|components?|pages?|templates?)/'
KC_QA_API_PATHS='(^|/)(controllers?|routes?|routing|api|middleware|handlers?|endpoints?|webhooks?|callbacks?|serializers?)(/|\.[A-Za-z0-9]+$)|(^|/)[^/]*(_controller|_serializer|[-_.]routes?|[-_.]middleware|[-_.]handler|[-_.]webhook|[-_.]callback)\.[A-Za-z0-9]+$'
KC_QA_TERMINAL_PATHS='\.(sh|bash|zsh|rake)$|(^|/)(bin|scripts?|cli|cmd|cron|jobs?|workers?|tasks)/|(^|/)(Makefile|[^/]*\.mk)$'

# kc_list_declared_surfaces <repo-root>: each surface the repo declares, "<name> <kind>...", one per line.
kc_list_declared_surfaces() {
  local config_file=$1/.claude/qa-surfaces.txt keyword surface_name evidence_kinds
  [ -f "$config_file" ] || return 0
  while read -r keyword surface_name evidence_kinds || [ -n "$keyword" ]; do
    [ "$keyword" = surface ] || continue
    [[ $surface_name =~ ^$KC_QA_SURFACE_NAME_PATTERN$ ]] || continue
    printf '%s %s\n' "$surface_name" "$evidence_kinds"
  done < "$config_file"
}

# kc_list_qa_commands <repo-root>: "<surface> <command>" for each qa line (or older walk line) the repo declares.
kc_list_qa_commands() {
  local config_file=$1/.claude/qa-surfaces.txt keyword surface_name qa_command
  [ -f "$config_file" ] || return 0
  while read -r keyword surface_name qa_command || [ -n "$keyword" ]; do
    [ "$keyword" != walk ] || keyword=qa
    [ "$keyword" = qa ] && [ -n "$qa_command" ] || continue
    printf '%s %s\n' "$surface_name" "$qa_command"
  done < "$config_file"
}

# kc_is_known_surface <surface> <repo-root>: true for a built-in surface or one the repo declares.
kc_is_known_surface() {
  [[ $1 =~ ^($KC_QA_SURFACES)$ ]] && return 0
  kc_list_declared_surfaces "$2" | awk -v name="$1" '$1 == name { found = 1 } END { exit !found }'
}

# kc_get_qa_config_problems <repo-root>: one line per .claude/qa-surfaces.txt line that cannot be
# used, so a mistyped answer fails loudly instead of being skipped.
kc_get_qa_config_problems() {
  local repo_root=$1 config_file=$1/.claude/qa-surfaces.txt line_number=0 glob_or_keyword surface_name evidence_kinds evidence_kind
  [ -f "$config_file" ] || return 0
  # An answer counts once it is committed, so it shows in the change's diff; an uncommitted or
  # untracked file would let the agent re-route its own QA unseen.
  if [ -n "$(git -C "$repo_root" status --porcelain -- .claude/qa-surfaces.txt 2>/dev/null)" ]; then
    echo ".claude/qa-surfaces.txt has changes that are not committed: commit the person's answer with the change, so the diff shows it"
  fi
  while read -r glob_or_keyword surface_name evidence_kinds || [ -n "$glob_or_keyword" ]; do
    line_number=$((line_number + 1))
    case "$glob_or_keyword" in '' | '#'*) continue ;; esac
    [ "$glob_or_keyword" != walk ] || glob_or_keyword=qa
    if [ "$glob_or_keyword" = surface ]; then
      if ! [[ $surface_name =~ ^$KC_QA_SURFACE_NAME_PATTERN$ ]] || [ -z "$evidence_kinds" ]; then
        echo ".claude/qa-surfaces.txt:$line_number: write surface <name> <evidence kind>... (kinds: ${KC_QA_EVIDENCE_KINDS//|/, })"
        continue
      fi
      for evidence_kind in $evidence_kinds; do
        [[ $evidence_kind =~ ^($KC_QA_EVIDENCE_KINDS)$ ]] || echo ".claude/qa-surfaces.txt:$line_number: $evidence_kind is no evidence kind (kinds: ${KC_QA_EVIDENCE_KINDS//|/, })"
      done
    elif [ "$glob_or_keyword" = qa ] && [ -z "$evidence_kinds" ]; then
      echo ".claude/qa-surfaces.txt:$line_number: write qa <surface> <command>: the command that runs QA on it"
    elif ! kc_is_known_surface "$surface_name" "$repo_root"; then
      echo ".claude/qa-surfaces.txt:$line_number: $surface_name is no known surface: declare it with surface $surface_name <evidence kind>..., or use one of ${KC_QA_SURFACES//|/, }"
    fi
  done < "$config_file"
}

# kc_get_qa_surface <path> <repo-root>: the surface its test takes, built in or declared by the repo.
kc_get_qa_surface() {
  local changed_path=$1 repo_root=$2 glob surface
  if [ -f "$repo_root/.claude/qa-surfaces.txt" ]; then
    while read -r glob surface _ || [ -n "$glob" ]; do
      case "$glob" in '' | '#'* | surface | qa | walk) continue ;; esac
      kc_is_known_surface "$surface" "$repo_root" || continue
      # shellcheck disable=SC2254 # the glob is the repo's pattern
      case "$changed_path" in $glob) printf '%s\n' "$surface"; return 0 ;; esac
    done < "$repo_root/.claude/qa-surfaces.txt"
  fi
  if printf '%s\n' "$changed_path" | grep -Eq "$KC_QA_EMAIL_PATHS"; then echo email; return 0; fi
  if printf '%s\n' "$changed_path" | grep -Eq "$KC_QA_MIGRATION_PATHS"; then echo migration; return 0; fi
  if printf '%s\n' "$changed_path" | grep -Eq "$KC_QA_MOBILE_PATHS"; then echo mobile; return 0; fi
  if printf '%s\n' "$changed_path" | grep -Eq "$KC_QA_BROWSER_FILES"; then echo browser; return 0; fi
  if printf '%s\n' "$changed_path" | grep -Eq "$KC_QA_API_PATHS" \
    || [ -n "$(kc_public_path_hit <(printf '%s\n' "$changed_path") "$repo_root")" ]; then echo api; return 0; fi
  if printf '%s\n' "$changed_path" | grep -Eq "$KC_QA_BROWSER_FOLDERS"; then echo browser; return 0; fi
  if printf '%s\n' "$changed_path" | grep -Eq "$KC_QA_TERMINAL_PATHS"; then echo terminal; return 0; fi
  echo unit
}

# kc_get_surface_evidence_kinds <surface>: the evidence kinds a built-in surface's test accepts (a
# surface the repo declares lists its own; check-walk-receipt.sh reads those). No surface (an older
# qa-item line) accepts every kind. Kinds: capture, request, curl, transcript.
kc_get_surface_evidence_kinds() {
  case "$1" in
    browser | email | mobile) echo "capture" ;;
    api) echo "curl request" ;;
    migration | terminal) echo "transcript" ;;
    unit) echo "transcript request capture" ;;
    *) echo "capture request curl transcript" ;;
  esac
}

# kc_describe_evidence_kinds <kinds>: the kinds in words, for a message that says what to give.
kc_describe_evidence_kinds() {
  local evidence_kind evidence_phrases=() phrase_count last_phrase leading_phrases last_separator=", or "
  for evidence_kind in $1; do
    case "$evidence_kind" in
      capture) evidence_phrases+=("a screenshot or recording") ;;
      request) evidence_phrases+=("a request line with its status (GET /orders/7 200)") ;;
      curl) evidence_phrases+=("a curl request and its saved response (curl -si https://host/orders/7: resp.txt)") ;;
      transcript) evidence_phrases+=("a run transcript (exit 0: run.txt)") ;;
    esac
  done
  phrase_count=${#evidence_phrases[@]}
  [ "$phrase_count" -gt 0 ] || return 0
  last_phrase=${evidence_phrases[phrase_count - 1]}
  if [ "$phrase_count" -eq 1 ]; then printf '%s' "$last_phrase"; return 0; fi
  [ "$phrase_count" -gt 2 ] || last_separator=" or "
  leading_phrases=$(printf '%s, ' "${evidence_phrases[@]:0:phrase_count - 1}")
  printf '%s%s%s' "${leading_phrases%, }" "$last_separator" "$last_phrase"
}

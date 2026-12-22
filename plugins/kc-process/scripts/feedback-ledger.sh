#!/usr/bin/env bash
# Lists every piece of feedback a session received, and checks the look-back's ledger of them, so
# the look-back (kc-process:do-a-task step 6) starts from a list
# instead of from what the agent remembers. A look-back written from memory keeps the corrections
# that were memorable and drops the rest, the same miss as a review that never lists its units.
#
#   feedback-ledger.sh list <transcript.jsonl> [--extra <file>]...
#       Prints one tab-separated line per item: <id> <source> <text>, ids F1, F2, ... in order.
#       From the session transcript (Claude Code keeps it at
#       ~/.claude/projects/<cwd with / as ->/<session id>.jsonl) it lists each message the
#       person typed, including ones typed while a turn ran (the task itself too, which the
#       ledger marks not-feedback); each answer to a question asked with a choice tool; each tool
#       call the person rejected; each interrupt; and each message another session relayed. Each
#       non-empty line of an --extra file (review comments, QA rows, one per line) is one item,
#       its source the file's name. Listing only: nothing is judged here.
#
#   feedback-ledger.sh check <list> <ledger> [--diff <file>]...
#                            [--rules <dir>]... [--repo <dir> --base <ref> [--held-by-cache-only]]
#       Fails unless the ledger gives every listed item one verdict, as a tab-separated line:
#         <id> lesson <rule id>[,<rule id>]...       a --diff (the lesson PR) adds a line that
#                                                     defines each id; a rule file with no ids (a
#                                                     working agreement) is named by its file
#                                                     name, which a --diff changes
#         <id> covered <rule id> <why it was missed> <what catches it now>
#                                                     a --rules dir, the rules as they were before
#                                                     the lesson PR, defines the id; a rule file
#                                                     with no ids is named by its file name, which
#                                                     a --rules dir holds in a `rules` or `.claude`
#                                                     folder (the dir itself may be one), or as
#                                                     CLAUDE.md, AGENTS.md or SKILL.md. A rule
#                                                     that existed and was still missed needs a
#                                                     box or a trigger, so the last field is
#                                                     `lesson:<rule id>[,<rule id>]...`, checked as
#                                                     a lesson is, or `no-change:<why the rule as
#                                                     written would have caught it>`
#         <id> one-off <reason>
#         <id> not-feedback <reason>
#       A ledger that holds a lesson (a `lesson` line, or a `covered` line whose catch is `lesson:`)
#       also holds one line `approved<TAB><the person's words>`: the lessons were shown to the
#       person, with each one's check, and they agreed before any check was built. With
#       --transcript <session.jsonl> the words must be the whole of a message the person typed after
#       the task, or of an answer they chose to a question tool call, in that transcript (as `list`
#       reads it), so they cannot be made up. A ledger holds at most one approved line.
#       Future rules are a check that blocks the mistake: a `lesson` (and a `covered` line's
#       `lesson:` catch) passes only when a --diff adds or changes a script, hook, test, eval,
#       CI workflow or lint-rule file. There is no prose-only escape; a lesson no check can hold
#       is not written as a rule.
#       With --repo (the lesson PR's checkout, at its head) and --base (the ref it branches from),
#       a lesson must also prove its check blocks the mistake: its line carries a field
#       `held-by:<test file>[::<case>]` (after the rule id; on a `covered` line, after the
#       catch), naming a test the --diff adds or changes. The check runs that test at HEAD (it
#       must pass), then again in a throwaway copy of HEAD with the lesson PR's non-test changes
#       put back to --base (it must fail), and reports which went wrong: a test that fails at
#       HEAD, or one that still passes with the change reverted, holds nothing. The test is run
#       as `bash <file> [<case>]` from the root of a temporary detached worktree of HEAD (removed on exit, so a
#       dirty working tree changes nothing); the case, when given, is its first argument. Without --repo a lesson is held when the diff changes any check file.
#       A held-by run is recorded under the checkout's git dir (kc-held-by/, or $KC_HELD_BY_CACHE_DIR),
#       keyed on HEAD's tree, the --base commit and the held-by field: the
#       next check of the same commit reads it instead of running the test twice again. --held-by-cache-only
#       (the push guard, which has a hook time limit) never runs a test: a held-by with no recorded run is
#       a problem that says to run this check once, which records it.
#       Every lesson record (a `lesson` line, and a `covered` line whose catch is `lesson:...`)
#       also states what it is a lesson of, as tab-separated tagged fields after the fields
#       above, in any order (each missing or empty one is its own problem):
#         class:<one sentence naming the class of mistake>
#         examples:<a>; <b>; <c>[; ...]  three or more cases from different areas, split on "; "; none
#                                        repeats a code token of the instance (see ladder)
#         ladder:<instance> -> <mechanism> -> <class>
#                                        the climb from the case the feedback was about, through
#                                        the check that blocked it, to the class; the class field
#                                        carries no code token (backticked words, identifiers, file
#                                        names, units) of the feedback item or the instance
#         must-not-fire:<a case the rule must leave alone>
#                                        e.g. a rule "every PR carries a video", said about a UI
#                                        change, must not fire on a PR with no UI change; or
#                                        "none, applies to all <reason>" when no case is exempt
#         mechanism:<check|guard|path-rule|skill|always-on>
#                                        the layer the lesson sits at, as kc-process:look-back's "Placing
#                                        a lesson by layer" ladder names them
#         why-not-higher:<why no higher layer holds it>
#                                        required unless the mechanism is check, the top layer
#         proof:<test file, eval, script or box id>
#                                        what fails without the lesson
#         home:<skill name, or a file path in --repo>
#                                        the skill or rule file the lesson goes in
#         purpose:<words quoted from that skill's description>
#                                        what the home is for, so a lesson is placed by purpose and
#                                        not by the nearest box (kc-process:look-back §LB9). With --repo, home
#                                        must name plugins/*/skills/<name>/SKILL.md, skills/<name>/SKILL.md
#                                        or a file in the checkout, and when that file has a
#                                        description: line, purpose must appear in it (case and
#                                        spacing ignored)
#       A rule id is written as the rules write it (`§B13`, `B13`, `WF14`). A line defines it when
#       it starts with it, after any list marker, checkbox or heading marks (`- [ ] §B13 ...`,
#       `### §B13. ...`, `- **B13.** ...`); a line that only cites it does not. --rules defaults
#       to the current directory, and only its Markdown files are read.
#
#   feedback-ledger.sh approval <ledger> [<transcript.jsonl>]
#       The look-back's approval: the `approved` line of the ledger (lookback-feedback.tsv in the branch's ledger
#       folder), as `check` judges it, and its words must name the look-back ("approve the look-back"), so
#       the words of a shape or plan approval never open a look-back. Prints the problem and exits 1, or
#       exits 0. kc-engineer's guard-shape.sh asks this before a look-back branch edits anything.
#       The ledger is always kept and updated; no check or guard of it blocks a push or a hand-off.
#
#   feedback-ledger.sh typed-reply <transcript.jsonl> <words> [--since <epoch seconds>]
#       Exits 0 when <words> are the whole of a message the person typed after the task (or an answer they
#       chose to a question tool call) in the transcript, as `list` reads it; 1 otherwise. A message another
#       session relayed, the agent's own text and a piece of a longer message never count. The plan guard
#       (process-plan.sh) asks this of its approval line. With --since only a message typed at or after that
#       time counts, the first one too, and no chosen answer (go-ahead.sh: a yes to what was shown then).
#
# Needs jq for `list`. Exits 0 when the ledger is complete, 1 with one line per problem, 2 on
# usage errors.
set -euo pipefail

# shellcheck source=lib/kit-path.sh
. "${0%/*}/lib/kit-path.sh"
reviewer_lib=$(kit_plugin_root kc-reviewer || echo /nonexistent)/scripts/lib

script_name=$(basename "$0")
usage() {
  awk '/^#   feedback-ledger.sh/ { show = 1 } /^# Needs jq/ { exit } show { sub(/^# ?/, ""); print }' "$0" >&2
  exit 2
}

# jq: binds $question_ids to the ids of the transcript's question tool (AskUserQuestion) calls.
# shellcheck disable=SC2016  # jq text: $question_ids is a jq variable, not a shell one
question_ids_jq='[.[]
      | select(.type == "assistant")
      | .message.content[]?
      | select(.type == "tool_use" and .name == "AskUserQuestion")
      | .id] as $question_ids'

# Prints the transcript's entries one per line, skipping a line that is not whole JSON (a session still
# writing its last line), so one bad line never hides the rest.
read_transcript() {
  jq -cR 'fromjson? // empty' "$1"
}

# Turns a JSONL transcript into "<source>\t<text>" lines, in order. An answer is the result of a
# question tool (AskUserQuestion) call, never a tool result that only reads like one. With <since> (epoch
# seconds), only entries written from then on.
list_transcript() {
  read_transcript "$1" | jq -L "$reviewer_lib" -rs --argjson since "${2:-0}" '
    include "typed-message";
    def oneline: gsub("[\t\r\n]+"; " ") | sub("^ +"; "") | sub(" +$"; "");
    '"$question_ids_jq"'
    | .[]
    | select(get_entry_time >= $since)
    | select(.isSidechain | not)  # a subagent'"'"'s entries: its prompt is another agent'"'"'s words
    | if .type == "user" and (.isCompactSummary | not) then
      if (.isMeta == true) then
        (message_texts[] | select(test("^Another Claude session sent a message")) | "session\t" + oneline)
      else
        (typed_texts |
          if test("^\\[Request interrupted") then "interrupt\t" + oneline else "typed\t" + oneline end),
        (.message.content | if type == "array" then .[] else empty end
          | select(.type == "tool_result")
          | (.content | if type == "array" then map(.text? // "") | join(" ") else tostring end) as $text
          | if (.tool_use_id as $id | $question_ids | index([$id])) then "answer\t" + ($text | oneline)
            elif ($text | test("^The user doesn.t want to proceed with this tool use")) then "rejected\t" + ($text | oneline)
            else empty end)
      end
    elif .type == "attachment" and .attachment.type == "queued_command" and .attachment.commandMode == "prompt" then
      (.attachment.prompt | if type == "array" then [.[] | select(.type == "text") | .text] else [tostring] end
        | .[] | select(is_not_typed | not) | "typed\t" + oneline)
    else empty end
  '
}

# Prints each answer the person chose (or typed) to a question tool call, one per line, from the
# answers the tool recorded: never from the result text, which repeats the question the agent wrote.
list_choices() {
  read_transcript "$1" | jq -rs '
    def oneline: gsub("[\t\r\n]+"; " ") | sub("^ +"; "") | sub(" +$"; "");
    '"$question_ids_jq"'
    | .[]
    | select(.type == "user" and (.toolUseResult | type) == "object")
    | select([.message.content[]? | select(.type == "tool_result") | .tool_use_id] | any(. as $id | $question_ids | index([$id])))
    | .toolUseResult.answers // {} | .[] | tostring | oneline
  '
}

# True when <words> are a reply of the person in <transcript>: the whole of a message they typed after
# the first (the first is the task), or the whole of an answer they chose to a question tool call.
# Case and outer spaces are ignored. A piece of a message is never enough: any message holds a piece
# that reads like a yes. With <since> (epoch seconds) only messages typed from then on count, and no choice.
is_person_reply() {
  local since=${3:-} entries
  # A worker's person types in another session (get_typed_texts in lib/hook-input.sh says why).
  set -- "${CLAUDE_PERSON_TRANSCRIPT:-$1}" "$2"
  # shellcheck source=/dev/null
  entries=$(. "$reviewer_lib/person-entries.sh" && print_person_entries "$1")
  { list_transcript /dev/stdin "${since:-0}" <<< "$entries" | grep '^typed'$'\t'; [ -n "$since" ] || list_choices /dev/stdin <<< "$entries" | sed 's/^/choice\t/'; } \
    | approval_words=$2 awk -F'\t' -v skipped_message_count="$([ -n "$since" ] && echo 0 || echo 1)" '
    BEGIN { words = tolower(ENVIRON["approval_words"]); gsub(/^[[:space:]]+|[[:space:]]+$/, "", words) }
    words == "" { exit }
    {
      text_start = length($1) + 2  # past the kind and its tab
      reply = tolower(substr($0, text_start))
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", reply)
    }
    $1 == "typed" && typed_count++ >= skipped_message_count && reply == words { found = 1 }
    $1 == "choice" && reply == words { found = 1 }
    END { exit !found }'
}

# Prints what is wrong with the `approved` line of <ledger>, or nothing: none, more than one, no words,
# or (with <transcript>) words that are not the person's reply.
get_approval_problem() {
  local ledger=$1 transcript=${2:-} approved_count approval_words
  approved_count=$(awk -F'\t' '$1 == "approved" { n++ } END { print n + 0 }' "$ledger" 2>/dev/null || echo 0)
  if [ "$approved_count" -eq 0 ]; then
    echo "no approved line: show the person every lesson with the check that will hold it, then record their reply as approved<TAB><their words, quoted exactly> before building any check"
    return 0
  fi
  if [ "$approved_count" -gt 1 ]; then
    echo "$approved_count approved lines: keep the one line that quotes the person's reply"
    return 0
  fi
  approval_words=$(awk -F'\t' '$1 == "approved" { print $2 }' "$ledger")
  [ -n "$approval_words" ] || { echo "the approved line quotes no words: quote the person's reply"; return 0; }
  [ -n "$transcript" ] || return 0
  is_person_reply "$transcript" "$approval_words" \
    || echo "\"$approval_words\" is not the person's reply in $transcript (the whole of a message they typed after the task, or of an answer they chose): quote their words, never write them; an approval given in an earlier session is asked again"
}

# True when <words> are a reply of the person in <transcript>: exit 2 on usage, handled by the caller.
run_typed_reply() {
  [ "$#" -eq 2 ] || { [ "$#" -eq 4 ] && [ "$3" = --since ] && grep -Eqx '[0-9]+' <<< "$4"; } || usage
  [ -r "$1" ] || { echo "$script_name: cannot read $1" >&2; exit 2; }
  is_person_reply "$1" "$2" "${4:-}"
}

run_approval() {
  [ "$#" -ge 1 ] && [ "$#" -le 2 ] || usage
  [ -r "$1" ] || { echo "$script_name: cannot read $1" >&2; exit 2; }
  local problem approval_words
  problem=$(get_approval_problem "$1" "${2:-}")
  if [ -z "$problem" ]; then
    # The approval of a look-back, not of a shape or a plan: its words name the look-back.
    approval_words=$(awk -F'\t' '$1 == "approved" { print $2 }' "$1")
    grep -Eiq 'look[ -]?back' <<< "$approval_words" \
      || problem="\"$approval_words\" does not name the look-back: a shape or plan approval never opens look-back edits; discuss every lesson, then ask the person to type \"approve the look-back\" and record that as approved<TAB><their words>"
  fi
  [ -n "$problem" ] || return 0
  echo "approved: $problem"
  return 1
}

run_list() {
  local transcript="" extra_feedback_files=()
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --extra) [ "$#" -ge 2 ] || usage; extra_feedback_files+=("$2"); shift 2 ;;
      -*) usage ;;
      *) [ -z "$transcript" ] || usage; transcript=$1; shift ;;
    esac
  done
  [ -n "$transcript" ] || usage
  command -v jq >/dev/null || { echo "$script_name: needs jq" >&2; exit 2; }
  [ -r "$transcript" ] || { echo "$script_name: cannot read $transcript" >&2; exit 2; }
  local extra_feedback_file
  for extra_feedback_file in ${extra_feedback_files[@]+"${extra_feedback_files[@]}"}; do
    [ -r "$extra_feedback_file" ] || { echo "$script_name: cannot read $extra_feedback_file" >&2; exit 2; }
  done
  {
    list_transcript "$transcript"
    for extra_feedback_file in ${extra_feedback_files[@]+"${extra_feedback_files[@]}"}; do
      awk -v source="$(basename "$extra_feedback_file")" 'NF { gsub(/\t/, " "); print source "\t" $0 }' "$extra_feedback_file"
    done
  } | awk -F'\t' '{ printf "F%d\t%s\n", NR, $0 }'
}

# True when a line of <file> defines <rule id>: the line starts with `§ID` or `**ID.**`, after any
# list marker, checkbox or heading marks, and the id is not the start of a longer one.
defines_rule_id() {
  local rule_id=${1#§} file=$2
  grep -Eq "^[[:space:]]*(-[[:space:]]+(\[[ xX]\][[:space:]]+)?|#+[[:space:]]+)?(§${rule_id}|\*\*${rule_id}\.\*\*)([^0-9A-Za-z]|$)" "$file"
}

# A file name as a pattern that matches it whole, for grep -E.
escape_file_name() {
  printf '%s' "$1" | sed 's/[][\.*^$+?(){}|]/\\&/g'
}

# Where rules live, as a path starting at a --rules dir's own name: a `rules` or `.claude` folder
# (the dir itself may be one), or a file an agent reads as instructions. A Markdown file anywhere
# else (a changelog, a readme) is not one.
readonly RULE_FILE_PATH='(^|/)(rules|\.claude)/|(^|/)(CLAUDE|AGENTS|SKILL)\.md$'

run_check() {
  # shellcheck source=/dev/null
  . "$reviewer_lib/risk-paths.sh"
  local feedback_list=${1:-} ledger=${2:-} diffs=() rules_dirs=() repo_dir="" base_ref="" held_by_cache_only=false transcript=""
  [ -n "$feedback_list" ] && [ -n "$ledger" ] || usage
  shift 2
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --diff) [ "$#" -ge 2 ] || usage; diffs+=("$2"); shift 2 ;;
      --rules) [ "$#" -ge 2 ] || usage; rules_dirs+=("$2"); shift 2 ;;
      --repo) [ "$#" -ge 2 ] || usage; repo_dir=$2; shift 2 ;;
      --base) [ "$#" -ge 2 ] || usage; base_ref=$2; shift 2 ;;
      --held-by-cache-only) held_by_cache_only=true; shift ;;
      --transcript) [ "$#" -ge 2 ] || usage; transcript=$2; shift 2 ;;
      *) usage ;;
    esac
  done
  [ "${#rules_dirs[@]}" -gt 0 ] || rules_dirs=(.)
  # --repo and --base go together: both or neither.
  local neither_option_given=false both_options_given=false
  if [ -z "$repo_dir" ] && [ -z "$base_ref" ]; then neither_option_given=true; fi
  if [ -n "$repo_dir" ] && [ -n "$base_ref" ]; then both_options_given=true; fi
  "$neither_option_given" || "$both_options_given" || usage
  ! $held_by_cache_only || [ -n "$repo_dir" ] || usage
  local input_path
  for input_path in "$feedback_list" "$ledger" ${transcript:+"$transcript"} ${diffs[@]+"${diffs[@]}"}; do
    [ -r "$input_path" ] || { echo "$script_name: cannot read $input_path" >&2; exit 2; }
  done

  local scratch_dir held_by_worktree="" added_lines changed_paths rule_lines_before rule_paths_before
  scratch_dir=$(mktemp -d)
  # The held-by worktree (see run_held_by_test) goes with the scratch folder, on return or exit. Inline, not a function:
  # a function's own return would fire the RETURN trap again.
  trap '[ -z "${held_by_worktree:-}" ] || git -C "${repo_dir:-}" worktree remove --force "${held_by_worktree:-}" > /dev/null 2>&1; held_by_worktree=""; [ -z "${scratch_dir:-}" ] || rm -rf "${scratch_dir:-}"; [ -z "${repo_dir:-}" ] || git -C "${repo_dir:-}" worktree prune > /dev/null 2>&1; true' RETURN EXIT
  added_lines=$scratch_dir/added
  changed_paths=$scratch_dir/changed
  rule_lines_before=$scratch_dir/rules
  rule_paths_before=$scratch_dir/rule-paths
  touch "$added_lines" "$changed_paths" "$rule_lines_before" "$rule_paths_before"
  # The lesson PRs' added lines, without their `+`, and the paths they change.
  for input_path in ${diffs[@]+"${diffs[@]}"}; do
    sed -n '/^+++ /d; s/^+//p' "$input_path" >> "$added_lines"
    sed -n 's|^+++ b/||p' "$input_path" >> "$changed_paths"
  done
  for input_path in "${rules_dirs[@]}"; do
    find "$input_path" -name '*.md' -type f -exec cat {} + >> "$rule_lines_before" 2>/dev/null || true
    (cd "$input_path" 2>/dev/null && find . -name '*.md' -type f | sed "s|^\.|$(basename "$(pwd -P)")|" | grep -E "$RULE_FILE_PATH") >> "$rule_paths_before" || true
  done

  # A path a check lives in: a script, hook, test, eval, CI workflow or lint-rule file.
  local has_check_file=false
  if grep -Eq "$KC_CHECK_PATHS" "$changed_paths"; then
    has_check_file=true
  fi

  local lesson_line_tags_from=4 covered_line_tags_from=6
  local problems=0 ledger_line row_kind item_id verdict verdict_detail why_missed what_catches_it seen=" " has_lesson=false
  record_problem() { echo "$1"; problems=$((problems + 1)); }
  # Each rule a lesson names is added by the lesson diff: an id it defines, or a file it changes.
  check_lesson_rules() {
    local rule escaped_name
    for rule in ${2//,/ }; do
      case "$rule" in
        *.*)
          escaped_name=$(escape_file_name "$rule")
          grep -Eq "(^|/)${escaped_name}\$" "$changed_paths" \
            || record_problem "$1: lesson $rule is not a file the lesson diff changes" ;;
        *) defines_rule_id "$rule" "$added_lines" || record_problem "$1: lesson $rule is not added by the lesson diff" ;;
      esac
    done
  }
  # Runs the held-by test at HEAD, then with the lesson's non-test changes reverted.
  check_held_by_test() {
    local item=$1 field=$2 spec test_file test_case held_result
    spec=${field#held-by:}
    test_file=${spec%%::*}
    test_case=""
    case "$spec" in *::*) test_case=${spec#*::} ;; esac
    [ -n "$test_file" ] || { record_problem "$item: held-by names no test file"; return; }
    grep -Fxq "$test_file" "$changed_paths" || { record_problem "$item: held-by $test_file is not a test the lesson diff adds or changes"; return; }
    # Several lessons often name one test: run each held-by once and reuse its result.
    held_result=$(awk -F'\t' -v spec="$spec" '$1 == spec { print $2; exit }' "$scratch_dir/held-results" 2>/dev/null || true)
    if [ -z "$held_result" ]; then
      held_result=$(read_held_by_cache "$spec")
      if [ -z "$held_result" ] && $held_by_cache_only; then
        record_problem "$item: held-by $test_file has no recorded run for this commit: run feedback-ledger.sh check --repo $repo_dir --base $base_ref once (it runs the test and records the result; the push guard only reads it, to stay within its time limit)"
        return
      fi
      if [ -z "$held_result" ]; then
        # Not inside the $( ) below: a subshell would lose the worktree it made, and the next held-by would find its path taken.
        make_held_by_worktree || { record_problem "$item: held-by $test_file could not run: could not make a temporary worktree of HEAD"; return; }
        held_result=$(run_held_by_test "$test_file" "$test_case")
        write_held_by_cache "$spec" "$held_result"
      fi
      printf '%s\t%s\n' "$spec" "$held_result" >> "$scratch_dir/held-results"
    fi
    case "$held_result" in
      fails-at-head) record_problem "$item: held-by $test_file fails at HEAD, so it proves nothing: fix the test or the change" ;;
      vacuous) record_problem "$item: held-by $test_file passes at HEAD and still passes with the lesson's non-test changes reverted, so it does not block the mistake: make it fail without the change" ;;
    esac
  }
  # The file a held-by run is recorded in: keyed on HEAD's tree, the base commit and the field, so a later
  # commit of other content, or another base, runs the test again.
  get_held_by_cache_file() {
    local cache_dir key
    cache_dir=${KC_HELD_BY_CACHE_DIR:-$(git -C "$repo_dir" rev-parse --absolute-git-dir 2>/dev/null)/kc-held-by}
    key=$(printf '%s\n%s\n%s\n' "$(git -C "$repo_dir" rev-parse 'HEAD^{tree}')" "$(git -C "$repo_dir" rev-parse "$base_ref^{commit}")" "$1" | git hash-object --stdin)
    printf '%s/%s' "$cache_dir" "$key"
  }
  read_held_by_cache() {
    local cache_file
    cache_file=$(get_held_by_cache_file "$1") || return 0
    [ ! -f "$cache_file" ] || cat "$cache_file"
  }
  write_held_by_cache() {
    local cache_file
    cache_file=$(get_held_by_cache_file "$1") || return 0
    mkdir -p "$(dirname "$cache_file")"
    printf '%s\n' "$2" > "$cache_file"
  }
  # The temporary worktree of HEAD every held-by test runs in (so a dirty working tree changes nothing): made once,
  # removed by the trap. Fails when git cannot make it.
  make_held_by_worktree() {
    [ -z "$held_by_worktree" ] || return 0
    git -C "$repo_dir" worktree add --detach --quiet "$scratch_dir/head-worktree" HEAD > /dev/null 2>&1 || return 1
    held_by_worktree=$scratch_dir/head-worktree
  }
  # Runs a held-by test at HEAD, in the worktree made above, and in a copy with the lesson's non-test changes
  # reverted; prints holds, fails-at-head or vacuous.
  run_held_by_test() {
    local test_file=$1 test_case=$2 path reverted
    if ! (cd "$held_by_worktree" && bash "$test_file" ${test_case:+"$test_case"}) > "$scratch_dir/head-run" 2>&1; then
      echo fails-at-head
      return
    fi
    reverted=$scratch_dir/reverted
    rm -rf "$reverted"; mkdir -p "$reverted"
    git -C "$repo_dir" archive HEAD | tar -x -C "$reverted"
    while IFS= read -r path; do
      [ "$path" != "$test_file" ] || continue
      if grep -Eq "$KC_RISK_TEST_PATHS" <<< "$path"; then continue; fi
      if git -C "$repo_dir" cat-file -e "$base_ref:$path" 2>/dev/null; then
        mkdir -p "$reverted/$(dirname "$path")"
        git -C "$repo_dir" show "$base_ref:$path" > "$reverted/$path"
      else
        rm -f "$reverted/$path"
      fi
    done < "$changed_paths"
    if (cd "$reverted" && bash "$test_file" ${test_case:+"$test_case"}) > "$scratch_dir/reverted-run" 2>&1; then
      echo vacuous
    else
      echo holds
    fi
  }
  # Each tagged field of a lesson line, from field number $2 on, as `name:value`.
  get_lesson_field() {
    local field_text
    field_text=$(printf '%s' "$ledger_line" | awk -F'\t' -v from="$2" -v tag="$1:" \
      'NR == 1 { for (i = from; i <= NF; i++) if (index($i, tag) == 1) found = substr($i, length(tag) + 1) } END { print found }')
    field_text=${field_text#"${field_text%%[![:space:]]*}"}
    printf '%s' "${field_text%"${field_text##*[![:space:]]}"}"
  }
  # The code tokens of a text, lowercase, one per line, so a class can be written without them:
  # backticked words, camelCase and snake_case identifiers, file names, and the unit of a number
  # (20cqw gives unit:cqw).
  get_code_tokens() {
    local min_token_length=3  # shorter ones (pt, e.g) are ordinary words or abbreviations
    {
      # shellcheck disable=SC2016  # the backticks are literal Markdown
      printf '%s' "$1" | grep -Eo '`[^`]+`' | tr -d '`' | grep -Eo '[A-Za-z0-9_.-]+' || true
      printf '%s' "$1" | grep -Eo '[a-z]+[A-Z][A-Za-z0-9]*|[A-Za-z0-9]+_[A-Za-z0-9_]+|[A-Za-z0-9_-]+\.(sh|js|jsx|ts|tsx|mjs|css|scss|json|ya?ml|md|rb|py|go|rs|html|toml|txt)' || true
      printf '%s' "$1" | grep -Eo '[0-9]+[A-Za-z]+' | sed -E 's/^[0-9]+/unit:/' || true
    } | awk -v min="$min_token_length" '{ plain = $0; sub(/^unit:/, "", plain); if (length(plain) >= min) print }' | tr '[:upper:]' '[:lower:]' | sort -u
  }
  # Prints the tokens (stdin) that a text contains as whole words. A unit token also matches a word
  # of the text that starts it with at most one letter fewer (cq in the class, cqw in the instance).
  get_tokens_found_in() {
    awk -v text="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" '
      BEGIN {
        min_word_length = 2  # a one-letter word starts every token
        padded_text = text; gsub(/[^a-z0-9._-]+/, " ", padded_text); padded_text = " " padded_text " "
        word_count = split(text, words, /[^a-z0-9]+/)
      }
      function is_unit_prefix(unit, word,   is_long_enough, starts_with_word, is_within_one_letter) {
        is_long_enough = (length(word) >= min_word_length)
        starts_with_word = (index(unit, word) == 1)
        is_within_one_letter = (length(unit) - length(word) <= 1)
        return is_long_enough && starts_with_word && is_within_one_letter
      }
      {
        token = $0; is_unit = (token ~ /^unit:/); sub(/^unit:/, "", token)
        if (index(padded_text, " " token " ") > 0) { print token; next }
        if (!is_unit) next
        for (i = 1; i <= word_count; i++) if (is_unit_prefix(token, words[i])) { print token; break }
      }'
  }
  # The ladder field is described in this file's header.
  check_lesson_ladder() {
    local item=$1 from=$2 ladder_step_count=3 has_wrong_step_count has_empty_step ladder_text instance step_count empty_step_count class_text item_text tokens hit example examples_text
    ladder_text=$(get_lesson_field ladder "$from")
    item_text=$(awk -F'\t' -v id="$item" '$1 == id { print $3; exit }' "$feedback_list")
    instance=""
    if [ -n "$ladder_text" ]; then
      instance=$(printf '%s' "$ladder_text" | awk -F' -> ' '{ print $1 }')
      read -r step_count empty_step_count <<< "$(printf '%s' "$ladder_text" | awk -F' -> ' '{ for (i = 1; i <= NF; i++) if ($i ~ /^[[:space:]]*$/) empty++; print NF, empty + 0 }')"
      has_wrong_step_count=false; has_empty_step=false
      if [ "$step_count" -ne "$ladder_step_count" ]; then has_wrong_step_count=true; fi
      if [ "$empty_step_count" -gt 0 ]; then has_empty_step=true; fi
      if $has_wrong_step_count || $has_empty_step; then
        record_problem "$item: lesson ladder: must read <instance> -> <mechanism> -> <class>, three non-empty steps"
      fi
    fi
    tokens=$(get_code_tokens "$item_text $instance")
    [ -n "$tokens" ] || return 0
    class_text=$(get_lesson_field class "$from")
    hit=$(printf '%s\n' "$tokens" | get_tokens_found_in "$class_text" | head -n 1)
    if [ -n "$hit" ]; then
      record_problem "$item: lesson class: names \"$hit\", a code token of the feedback or its fix; state the class without it (the habit that catches the whole kind of mistake, not the instance it came from)"
    fi
    examples_text=$(get_lesson_field examples "$from")
    while [ -n "$examples_text" ]; do
      example=${examples_text%%; *}
      hit=$(printf '%s\n' "$tokens" | get_tokens_found_in "$example" | head -n 1)
      if [ -n "$hit" ]; then
        record_problem "$item: lesson examples: \"$example\" repeats \"$hit\" from the instance; give cases from other areas that share none of its tokens"
      fi
      case "$examples_text" in *"; "*) examples_text=${examples_text#*; } ;; *) examples_text="" ;; esac
    done
  }
  # A lesson record names its class, three unlike examples, the layer it sits at, why no higher
  # layer holds it, and its proof. $1 is the item, $2 the number of the first tagged field.
  check_lesson_record() {
    local item=$1 from=$2 tag field_text rest example example_count=0 empty_example=false min_lesson_examples=3
    local is_why_not_higher_tag mechanism_is_check is_optional_why_not_higher
    for tag in class examples must-not-fire mechanism why-not-higher proof ladder home purpose; do
      field_text=$(get_lesson_field "$tag" "$from")
      if [ -n "$field_text" ]; then continue; fi
      is_why_not_higher_tag=false
      mechanism_is_check=false
      is_optional_why_not_higher=false
      [ "$tag" = why-not-higher ] && is_why_not_higher_tag=true
      [ "$(get_lesson_field mechanism "$from")" = check ] && mechanism_is_check=true
      if "$is_why_not_higher_tag" && "$mechanism_is_check"; then is_optional_why_not_higher=true; fi
      if printf '%s' "$ledger_line" | tr '\t' '\n' | tail -n +"$from" | grep -q "^$tag:"; then
        record_problem "$item: lesson $tag: is empty"
      elif ! "$is_optional_why_not_higher"; then
        record_problem "$item: lesson is missing $tag:"
      fi
    done
    field_text=$(get_lesson_field examples "$from")
    if [ -n "$field_text" ]; then
      rest=$field_text
      while :; do
        example=${rest%%; *}
        example_count=$((example_count + 1))
        [ -n "${example//[[:space:]]/}" ] || empty_example=true
        case "$rest" in *"; "*) rest=${rest#*; } ;; *) break ;; esac
      done
      if [ "$empty_example" = true ]; then
        record_problem "$item: lesson examples: has an empty example"
      elif [ "$example_count" -lt "$min_lesson_examples" ]; then
        record_problem "$item: lesson examples: has one example; a lesson needs $min_lesson_examples unlike cases, separated by \"; \""
      fi
    fi
    field_text=$(get_lesson_field must-not-fire "$from")
    case "$field_text" in
      none | 'none,'*)
        if ! grep -Eq '^none, applies to all [^[:space:]]+([[:space:]]+[^[:space:]]+)+' <<< "$field_text"; then
          record_problem "$item: lesson must-not-fire:$field_text needs a case the rule must leave alone, or \"none, applies to all <reason>\""
        fi ;;
    esac
    check_lesson_ladder "$item" "$from"
    field_text=$(get_lesson_field mechanism "$from")
    case "$field_text" in
      "" | check | guard | path-rule | skill | always-on) ;;
      *) record_problem "$item: lesson mechanism:$field_text is not one of check, guard, path-rule, skill, always-on" ;;
    esac
    check_lesson_home "$item" "$from"
  }
  # Prints the file a home: field names in --repo: a path, or a skill's SKILL.md; nothing when none.
  find_home_file() {
    local home=$1 candidate
    for candidate in "$repo_dir/$home" "$repo_dir"/plugins/*/skills/"$home"/SKILL.md "$repo_dir/skills/$home/SKILL.md"; do
      if [ -f "$candidate" ]; then printf '%s' "$candidate"; return 0; fi
    done
  }
  # Lowercases and squeezes spacing, so a quote matches whatever its case and line breaks.
  normalize_text() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -s '[:space:]' ' '; }
  # A lesson is placed by what its home is for: purpose: is quoted from the home's description (§LB9).
  check_lesson_home() {
    local item=$1 from=$2 home purpose home_file description
    home=$(get_lesson_field home "$from")
    purpose=$(get_lesson_field purpose "$from")
    if [ -z "$repo_dir" ] || [ -z "$home" ] || [ -z "$purpose" ]; then return 0; fi
    home_file=$(find_home_file "$home")
    if [ -z "$home_file" ]; then
      record_problem "$item: lesson home:$home names no skill or file in $repo_dir; name the skill whose purpose the lesson fits, or add the new skill it needs"
      return 0
    fi
    # The description: line and any indented lines that continue it, up to the closing fence.
    description=$(awk '/^---$/ { fences++; next } fences != 1 { next } /^description:/ { sub(/^description:[[:space:]]*/, ""); text = $0; reading = 1; next } reading && /^[[:space:]]/ { text = text " " $0; next } { reading = 0 } END { print text }' "$home_file")
    [ -n "$description" ] || return 0
    case "$(normalize_text "$description")" in
      *"$(normalize_text "$purpose")"*) ;;
      *) record_problem "$item: lesson purpose: \"$purpose\" is not in the description of $home; quote what it is for, and when the lesson does not fit that, place it where it does or propose a new skill" ;;
    esac
  }
  # A lesson is held by a check in the diff; a ledger field cannot stand in for one.
  check_lesson_is_held() {
    if [ -n "$repo_dir" ]; then
      local held_field
      held_field=$(printf '%s' "$ledger_line" | tr '\t' '\n' | grep '^held-by:' | tail -n 1 || true)
      if [ -z "$held_field" ]; then
        record_problem "$1: lesson has no held-by:<test file>[::<case>]: name the test that fails without the change"
      else
        check_held_by_test "$1" "$held_field"
      fi
      return 0
    fi
    [ "$has_check_file" = true ] && return 0
    record_problem "$1: lesson is prose with no check: the lesson diff adds or changes no script, hook, test, eval, CI workflow or lint-rule file"
  }
  # The lessons were shown and agreed before they were built: an `approved` line, its words typed by the person.
  check_lesson_approval() {
    "$has_lesson" || return 0
    local approval_problem
    approval_problem=$(get_approval_problem "$ledger" "$transcript")
    [ -z "$approval_problem" ] || record_problem "approved: $approval_problem"
  }
  while IFS= read -r ledger_line || [ -n "$ledger_line" ]; do
    [ -n "$ledger_line" ] || continue
    # A separator that is not whitespace, so `read` keeps an empty field instead of skipping it.
    IFS=$'\x1f' read -r row_kind verdict verdict_detail why_missed what_catches_it _ <<< "${ledger_line//$'\t'/$'\x1f'}"
    # The approved row is judged whole by check_lesson_approval; every other row is one feedback item.
    [ "$row_kind" != approved ] || continue
    item_id=$row_kind
    case "$seen" in *" $item_id "*) record_problem "$item_id: listed twice in the ledger"; continue ;; esac
    seen="$seen$item_id "
    grep -q "^$item_id"$'\t' "$feedback_list" || { record_problem "$item_id: not on the feedback list"; continue; }
    case "$verdict" in
      lesson)
        has_lesson=true
        [ -n "$verdict_detail" ] || { record_problem "$item_id: lesson names no rule id"; continue; }
        check_lesson_rules "$item_id" "$verdict_detail"
        check_lesson_record "$item_id" "$lesson_line_tags_from"
        check_lesson_is_held "$item_id" ;;
      covered)
        [ -n "$verdict_detail" ] || { record_problem "$item_id: covered names no rule id"; continue; }
        case "$verdict_detail" in
          *.*)
            grep -Eq "(^|/)$(escape_file_name "$verdict_detail")\$" "$rule_paths_before" \
              || record_problem "$item_id: covered by $verdict_detail, which is not a rule file" ;;
          *) defines_rule_id "$verdict_detail" "$rule_lines_before" || record_problem "$item_id: covered by $verdict_detail, which no rule file had" ;;
        esac
        [ -n "$why_missed" ] || record_problem "$item_id: covered by $verdict_detail says nothing on why it was still missed"
        case "$what_catches_it" in
          lesson:?*)
            has_lesson=true
            check_lesson_rules "$item_id" "${what_catches_it#lesson:}"
            check_lesson_record "$item_id" "$covered_line_tags_from"
            check_lesson_is_held "$item_id" ;;
          no-change:?*) ;;
          *) record_problem "$item_id: covered by $verdict_detail says nothing on what catches the miss now (lesson:<rule id> or no-change:<why>)" ;;
        esac ;;
      one-off | not-feedback)
        [ -n "$verdict_detail" ] || record_problem "$item_id: $verdict gives no reason" ;;
      *) record_problem "$item_id: '$verdict' is not lesson, covered, one-off or not-feedback" ;;
    esac
  done < "$ledger"

  check_lesson_approval
  local listed_id
  while IFS=$'\t' read -r listed_id _; do
    [ -n "$listed_id" ] || continue
    case "$seen" in *" $listed_id "*) ;; *) record_problem "$listed_id: no verdict in the ledger" ;; esac
  done < "$feedback_list"

  if [ "$problems" -gt 0 ]; then
    echo "ledger: $problems problem(s)" >&2
    return 1
  fi
  echo "ledger: $(grep -c . "$feedback_list") item(s), each with a verdict"
}

[ "$#" -ge 1 ] || usage
subcommand=$1
shift
case "$subcommand" in
  list) run_list "$@" ;;
  check) run_check "$@" ;;
  approval) run_approval "$@" ;;
  typed-reply) run_typed_reply "$@" ;;
  *) usage ;;
esac

#!/usr/bin/env bash
# Checks a shape file (kc-engineer:shape-the-change): its seventeen boxes §SH1 to §SH17 (the sixteen
# dimensions it grades, in the order of DIMENSIONS below, then the approval) are ticked and answered, each
# dimension line carries evidence this script can see, and the shapes, flag, failure and approval lines have
# the formats the skill's template shows.
#
# A dimension line reads `- [x] §SH<n> <dimension>: <answer> | evidence: <evidence>`, the evidence being one of:
#   search: <read-only command> => <n> hits   a search and its hit count (non-empty output lines); on the existing
#                                             line (§SH2) the command is run again from the repo root and the
#                                             count must match
#   <path>:<line>                             a place in the repo; the file must exist and have that line
#   <n> <what>                                a number, with what was counted or measured
#   n/a: <reason of three or more words>      why the dimension does not apply; a bare n/a fails
# A shape that is not trivial also carries one `- wheel: <job in plain words> | searched: <what> => <n> hits | verdict:
# <three or more words>` line: what the whole change does and what was searched for something that already does it.
# A shape whose §SH13 (user) evidence is not n/a, so a person sees something change, also needs a
# `design: <link or file>` line. When the agent finds no design (the ticket, its description, its project), the
# line is `design: none found` plus where it looked (two or more words); the person is never asked. The older
# `design: none: "<the person's words>"` still passes.
# The plan (§SH17's approval line, `- path:` lines and `- step <name>:` lines) is graded too, by kc-process's
# process-plan.sh check, when kc-process is installed; its problems are printed with a "plan:" prefix.
# A file whose first line is `trivial: ...` answers only the existing: and scope: lines after it, with the
# same kinds of evidence.
#
# Usage: check-shape.sh <shape-file.md> [--root <repo>] [--findings <file>]
#        check-shape.sh --dimensions
#   --root        the repo searches run in and paths are read from (default: the git top level of the current
#                 folder, else the current folder)
#   --findings    a note-finding.sh file of review findings: a unit with two or more findings needs a
#                 `- reopened: <finding> | <what the shape now says> | approval: "<words>"` line, and a
#                 trivial declaration cannot stand (step 9: the shape is reopened when fixes stack)
#   --dimensions  prints the sixteen dimension names, one per line, and exits 0
# Prints one line per problem and exits 1 when there is any, 0 when the file passes, 2 on a usage
# error or an unreadable file.
set -euo pipefail

script_name=$(basename "$0")
# shellcheck source=../../../scripts/lib/kit-path.sh
. "$(dirname "$0")/../../../scripts/lib/kit-path.sh"
readonly DIMENSIONS="need existing ownership simplicity scale correctness data compatibility performance security failure testability user convention cost-to-keep scope"
usage() { echo "usage: $script_name <shape-file.md> [--root <repo>] [--findings <file>] | $script_name --dimensions" >&2; exit 2; }
if [ "${1:-}" = --dimensions ]; then
  [ "$#" -eq 1 ] || usage
  printf '%s\n' "$DIMENSIONS" | tr ' ' '\n' | sed 's/-/ /g'
  exit 0
fi
[ "$#" -ge 1 ] || usage
shape_file=$1
shift
root=""
findings_file=""
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] || usage
  case "$1" in
    --root) root=$2 ;;
    --findings) findings_file=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[ -r "$shape_file" ] || { echo "$script_name: cannot read $shape_file" >&2; exit 2; }
[ -z "$findings_file" ] || [ -r "$findings_file" ] || { echo "$script_name: cannot read $findings_file" >&2; exit 2; }
[ -n "$root" ] || root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
[ -d "$root" ] || { echo "$script_name: no folder $root" >&2; exit 2; }

dimension_count=$(wc -w <<< "$DIMENSIONS" | tr -d ' ')
box_count=$((dimension_count + 1))
approval_box=$box_count
shapes_box=4
rollout_box=8
failures_box=11
evidence_file=$(mktemp)
trap 'rm -f "$evidence_file"' EXIT
min_words=4
min_na_words=3
min_shapes=2
min_looked_words=2
min_reason_words=3
min_approval_words=2

awk_problems=$(awk -v evidence_file="$evidence_file" -v dimension_names="$DIMENSIONS" -v dimension_count="$dimension_count" -v box_count="$box_count" -v shapes_box="$shapes_box" -v rollout_box="$rollout_box" \
  -v failures_box="$failures_box" -v approval_box="$approval_box" -v min_words="$min_words" \
  -v min_looked_words="$min_looked_words" -v min_shapes="$min_shapes" -v min_reason_words="$min_reason_words" -v min_approval_words="$min_approval_words" -v min_na_words="$min_na_words" '
  function report_problem(text) { print text; problems++ }
  BEGIN { split(dimension_names, dimension_list, " "); for (k in dimension_list) if (dimension_list[k] == "user") user_box = k + 0 }
  function get_dimension_label(id,   label) { if (id == box_count) return "approval"; label = dimension_list[id]; gsub(/-/, " ", label); return label }
  function trim(text) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", text); return text }
  function count_words(text,   parts) { text = trim(text); if (text == "") return 0; return split(text, parts, /[[:space:]]+/) }
  function is_gap_only(reason,   lowered) {
    lowered = tolower(reason)
    if (lowered !~ /backfill|back-fill|migrat|deploy|data gap|existing (rows|records|data)|old (rows|records|data)|release order|ship order|until the data/) return 0
    if (lowered ~ /customer|pilot|beta|opt-in|opt in|staged|gradual|announce|launch|training|(^|[^a-z])products?([^a-z]|$)|rollout to|early access/) return 0
    return 1
  }
  function check_pick_line(line,   picked, picked_label, pick_reason) {
    if (line == "") { report_problem("§SH" shapes_box ": no \"- pick: <label> <why>\" line"); return }
    picked = line; sub(/^[[:space:]]*- pick:[[:space:]]*/, "", picked)
    picked_label = picked; sub(/[^A-Za-z0-9].*$/, "", picked_label)
    if (!(picked_label in shape_labels)) report_problem("§SH" shapes_box ": the pick must start with the label of a shape above (" picked_label " is not one)")
    pick_reason = picked; sub(/^[A-Za-z0-9]+/, "", pick_reason)
    if (count_words(pick_reason) < min_words) report_problem("§SH" shapes_box ": the pick needs its reason, at least " min_words " words")
  }
  function check_flag_line(line,   flag_text, flag_field_count, parts, change, answer, reason, decider, lowered_decider) {
    flag_text = line
    sub(/^[[:space:]]*- flag:[[:space:]]*/, "", flag_text)
    flag_field_count = split(flag_text, parts, /\|/)
    change = trim(parts[1]); answer = tolower(trim(parts[2])); reason = trim(parts[3]); decider = trim(parts[4])
    if (flag_field_count != 4 || change == "" || answer !~ /^(yes|no)$/ || reason !~ /^[Rr]eason:/ || decider !~ /^[Dd]ecided-by:/) {
      report_problem("§SH" rollout_box ": flag line must read \"- flag: <change> | yes|no | reason: <why> | decided-by: <who>\", got: " line)
      return
    }
    sub(/^[Rr]eason:[[:space:]]*/, "", reason)
    sub(/^[Dd]ecided-by:[[:space:]]*/, "", decider)
    lowered_decider = tolower(decider)
    if (count_words(reason) < min_reason_words) report_problem("§SH" rollout_box ": flag \"" change "\" has no reason of at least " min_reason_words " words")
    if (decider == "" || lowered_decider ~ /^(me|i|claude|agent|assistant|ai|model|self|the agent|n\/a|none|tbd)$/) \
      report_problem("§SH" rollout_box ": flag \"" change "\" needs decided-by naming the person who decided, not the agent")
    if (answer == "yes" && is_gap_only(reason)) \
      report_problem("§SH" rollout_box ": flag \"" change "\" is justified by a data or deploy gap only; a flag is a product rollout decision (who sees it, when). Solve a backfill or deploy order with compatibility and order, or state the product reason")
    flag_lines++
  }
  /^[[:space:]]*$/ { next }
  !started {
    started = 1
    if (tolower($0) ~ /^trivial:/) { trivial = 1; trivial_line = $0 }
  }
  trivial && match(tolower($0), /^[[:space:]]*(- )?(existing|scope):/) {
    trivial_label = $0
    sub(/:.*$/, "", trivial_label)
    gsub(/^[[:space:]]*(- )?/, "", trivial_label)
    text = $0
    sub(/^[^:]*:[[:space:]]*/, "", text)
    print "trivial-" tolower(trivial_label) "\t" trim(text) >> evidence_file
    trivial_answered[tolower(trivial_label)] = 1
    next
  }
  /^#/ { current_box = 0; next }
  /^[[:space:]]*- \[[ xX]\] §SH[0-9]+([^0-9]|$)/ {
    id = $0
    sub(/^[[:space:]]*- \[[ xX]\] §SH/, "", id)
    sub(/[^0-9].*$/, "", id)
    id += 0
    current_box = id
    seen[id]++
    ticked[id] = ($0 ~ /^[[:space:]]*- \[[xX]\]/)
    head_label = $0
    sub(/^[[:space:]]*- \[[ xX]\] §SH[0-9]+[[:space:]]*/, "", head_label)
    sub(/:.*$/, "", head_label)
    head_label = tolower(trim(head_label))
    expected_label = get_dimension_label(id)
    is_box_id = id >= 1 && id <= box_count
    has_template_label = head_label == expected_label
    if (is_box_id && !has_template_label) report_problem("§SH" id ": the box is \"" head_label "\", it grades \"" expected_label "\"; keep the label from the template")
    answer_text = $0
    sub(/^[[:space:]]*- \[[ xX]\] §SH[0-9]+[^:]*:?/, "", answer_text)
    if (id <= dimension_count && match(answer_text, /\|[[:space:]]*evidence:/)) {
      evidence_text = substr(answer_text, RSTART + RLENGTH)
      answer_text = substr(answer_text, 1, RSTART - 1)
      print id "\t" trim(evidence_text) >> evidence_file
      has_evidence[id] = 1
      evidence_of[id] = trim(evidence_text)
    }
    box_answers[id] = answer_text
    next
  }
  /^[[:space:]]*(- )?design:/ { design_line = $0; next }
  current_box > 0 {
    box_answers[current_box] = box_answers[current_box] " " $0
    if ($0 ~ /^[[:space:]]*- shape [A-Za-z0-9]+:/) {
      label = $0; sub(/^[[:space:]]*- shape /, "", label); sub(/:.*$/, "", label)
      if (!(label in shape_labels)) { shape_labels[label] = 1; shape_count++ }
    }
    if ($0 ~ /^[[:space:]]*- pick:/) pick_line = $0
    if (current_box == rollout_box && $0 ~ /^[[:space:]]*- flag:/) check_flag_line($0)
    if (current_box == failures_box && $0 ~ /^[[:space:]]*- failure:/) {
      if ($0 ~ /\|[[:space:]]*noticed-by:[[:space:]]*[^[:space:]]/) failure_lines++
      else report_problem("§SH" failures_box ": failure line must read \"- failure: <mode> | noticed-by: <signal>\", got: " $0)
    }
  }
  END {
    if (trivial) {
      lowered_trivial_line = tolower(trivial_line)
      has_all_no_phrases = 1
      if (lowered_trivial_line !~ /no new storage/) { report_problem("trivial: the line must say \"no new storage\""); has_all_no_phrases = 0 }
      if (lowered_trivial_line !~ /no new unit/) { report_problem("trivial: the line must say \"no new unit\""); has_all_no_phrases = 0 }
      if (lowered_trivial_line !~ /no behaviour move|no behavior move/) { report_problem("trivial: the line must say \"no behaviour move\""); has_all_no_phrases = 0 }
      trivial_reason_text = lowered_trivial_line
      gsub(/trivial:|no new storage|no new unit|no behaviou?r move/, "", trivial_reason_text)
      gsub(/[,.:;-]/, " ", trivial_reason_text)
      if (has_all_no_phrases && count_words(trivial_reason_text) < min_words) report_problem("trivial: give the reason in at least " min_words " words after the three \"no\" phrases")
      if (!trivial_answered["existing"]) report_problem("trivial: also answer \"existing: <evidence>\" (what the codebase already has for this, as a search and its hit count, a path:line, a number or n/a: <reason>)")
      if (!trivial_answered["scope"]) report_problem("trivial: also answer \"scope: <evidence>\" (what the change touches, as a number, a path:line or n/a: <reason>)")
      exit (problems > 0)
    }
    for (n = 1; n <= box_count; n++) {
      if (!(n in seen)) { report_problem("§SH" n ": missing; copy the box from kc-engineer:shape-the-change and fill it"); continue }
      if (seen[n] > 1) report_problem("§SH" n ": listed " seen[n] " times; keep one")
      if (!ticked[n]) { report_problem("§SH" n ": the box is not ticked; fill it, then tick it"); continue }
      if (n <= dimension_count && !(n in has_evidence)) report_problem("§SH" n ": no \"| evidence: <evidence>\" on the box line: a search and its hit count, a path:line, a number or n/a: <reason of " min_na_words " or more words>")
      if (count_words(box_answers[n]) < min_words) report_problem("§SH" n ": the answer is under " min_words " words")
      lowered_answer = tolower(box_answers[n])
      if (lowered_answer ~ /(^|[^a-z])(todo|tbd)([^a-z]|$)/ || lowered_answer ~ /fill in/) report_problem("§SH" n ": unfinished (TODO, TBD or fill in)")
    }
    # A change a person sees is shaped beside its design: a link or file, or `none:` with their words.
    if ((user_box in evidence_of) && tolower(evidence_of[user_box]) !~ /^n\/a/) {
      design_text = design_line; sub(/^[[:space:]]*(- )?design:[[:space:]]*/, "", design_text)
      if (design_line == "" || trim(design_text) == "") report_problem("design: this change shows a person something (§SH" user_box " is not n/a), so the shape needs a \"design: <link or file>\" line, or \"design: none found\" plus where you looked (the ticket, its description, its project); open the design before building")
      else if (tolower(design_text) ~ /^none found/) {
        looked_in = design_text; sub(/^[Nn][Oo][Nn][Ee] [Ff][Oo][Uu][Nn][Dd]/, "", looked_in); gsub(/[^A-Za-z0-9]+/, " ", looked_in)
        if (count_words(looked_in) < min_looked_words) report_problem("design: none found needs where you looked, at least " min_looked_words " words (design: none found: looked in the ticket, its description and its project)")
      } else if (tolower(design_text) ~ /^none/) {
        quoted_design = design_text; sub(/^[^"]*"/, "", quoted_design); sub(/".*$/, "", quoted_design)
        if (design_text !~ /"[^"]+"/ || count_words(quoted_design) < min_approval_words) report_problem("design: none needs the own words of the person quoted (design: none: \"<their words>\"), at least " min_approval_words " words")
      }
    }
    if ((shapes_box in seen) && shape_count < min_shapes) report_problem("§SH" shapes_box ": compare at least " min_shapes " shapes, as lines \"- shape A: ...\" and \"- shape B: ...\"")
    if (shapes_box in seen) check_pick_line(pick_line)
    if ((rollout_box in seen) && flag_lines == 0) report_problem("§SH" rollout_box ": no flag line; one per change, \"- flag: <change> | yes|no | reason: <why> | decided-by: <who>\"")
    if ((failures_box in seen) && failure_lines == 0) report_problem("§SH" failures_box ": no failure line; \"- failure: <mode> | noticed-by: <signal>\"")
    if ((approval_box in seen) && ticked[approval_box]) {
      approval_text = box_answers[approval_box]
      has_quote = match(approval_text, /"[^"]+"/)
      quoted_words = approval_text
      sub(/^[^"]*"/, "", quoted_words)
      sub(/".*$/, "", quoted_words)
      if (!has_quote || count_words(quoted_words) < min_approval_words) \
        report_problem("§SH" approval_box ": quote the approval words of the person verbatim, at least " min_approval_words " words between double quotes")
    }
    exit (problems > 0)
  }
' "$shape_file") || true

[ -z "$awk_problems" ] || printf '%s\n' "$awk_problems"
problems=$(printf '%s' "$awk_problems" | grep -c . || true)
note_problem() { printf '%s\n' "$1"; problems=$((problems + 1)); }

# Sets the flags a read-only search may use with the program $1 (git: with its subcommand $2), as space-padded lists:
# short_plain and short_value hold one-letter flags (short_value ones take a value), long_plain and long_value hold
# whole flags (long_value ones take a value). Returns 1 for a program that is not allowed. Any flag not listed is
# refused, so a flag that writes a file or runs a program (sort -o, rg --pre, git grep -O) stays out by omission.
set_flag_allowlist() {
  local digits=0123456789
  short_plain='' short_value='' long_plain='' long_value='' flag_program=$1
  case "$1" in
    rg)
      short_plain=nNiIsSwxvclLhHuUaoFPqp short_value=eABCgtTmMjdEfr
      long_plain=' --files --files-with-matches --files-without-match --count --count-matches --line-number --no-line-number --ignore-case --smart-case --case-sensitive --word-regexp --line-regexp --invert-match --fixed-strings --hidden --no-ignore --heading --no-heading --with-filename --no-filename --only-matching --quiet --multiline --null --follow --text --column --no-messages --pretty --pcre2 --json --stats '
      long_value=' --regexp --glob --iglob --type --type-not --max-count --context --after-context --before-context --max-depth --replace --file --threads --max-columns --sort --sortr --color ' ;;
    grep | egrep | fgrep)
      short_plain=EFGPiIvwxcLlhHnoqsrRabTuUzZ$digits short_value=efABCmdD
      long_plain=' --recursive --dereference-recursive --ignore-case --no-ignore-case --invert-match --word-regexp --line-regexp --count --files-with-matches --files-without-match --no-filename --with-filename --line-number --only-matching --quiet --silent --no-messages --text --fixed-strings --extended-regexp --basic-regexp --perl-regexp --null --null-data --initial-tab --byte-offset --color --no-color '
      long_value=' --regexp --file --max-count --context --after-context --before-context --include --exclude --exclude-dir --directories --devices --binary-files --label ' ;;
    git)
      case "${2:-}" in
        grep)
          flag_program=git-grep short_plain=aIivwhHnlLcopWqzEFGPr$digits short_value=efABCm
          long_plain=' --no-index --cached --untracked --no-exclude-standard --exclude-standard --full-name --column --heading --break --no-color --color --ignore-case --invert-match --word-regexp --text --files-with-matches --files-without-match --count --line-number --only-matching --quiet --fixed-strings --extended-regexp --basic-regexp --perl-regexp --recursive --and --or --not --all-match --show-function --function-context --null '
          long_value=' --max-depth --max-count --context --after-context --before-context --regexp --file ' ;;
        log | show | diff | rev-list)
          flag_program=git-history short_plain=pswbqzMCEFPia$digits short_value=nSGUL
          long_plain=' --oneline --stat --shortstat --numstat --dirstat --name-only --name-status --summary --patch --no-patch --cached --staged --no-color --color --no-merges --merges --first-parent --all --branches --tags --remotes --follow --graph --decorate --no-decorate --reverse --quiet --exit-code --check --word-diff --color-words --minimal --patience --histogram --find-renames --find-copies --find-copies-harder --no-renames --full-index --abbrev-commit --no-abbrev-commit --abbrev --no-abbrev --left-right --cherry-pick --topo-order --date-order --ignore-all-space --ignore-space-change --ignore-space-at-eol --text --raw --count --root --pickaxe-all --regexp-ignore-case --extended-regexp --fixed-strings --perl-regexp --invert-grep --all-match --no-index --relative --pretty --format --no-ext-diff '
          long_value=' --since --until --after --before --author --committer --grep --max-count --skip --diff-filter --unified --date ' ;;
        rev-parse)
          flag_program=git-rev-parse short_plain=q
          long_plain=' --show-toplevel --git-dir --absolute-git-dir --git-common-dir --is-inside-work-tree --is-bare-repository --show-prefix --show-cdup --abbrev-ref --symbolic --symbolic-full-name --verify --quiet --short --all --branches --tags --remotes ' ;;
        blame)
          flag_program=git-blame short_plain=wMCeslfnbpt short_value=L
          long_plain=' --porcelain --line-porcelain --incremental --show-name --show-number --show-email --root --abbrev --date --minimal --first-parent ' ;;
        ls-files)
          flag_program=git-ls-files short_plain=cdmosukzvti short_value=x
          long_plain=' --cached --deleted --modified --others --ignored --stage --unmerged --killed --exclude-standard --full-name --error-unmatch --directory --no-empty-directory --recurse-submodules --eol --deduplicate '
          long_value=' --exclude ' ;;
        *) return 1 ;;
      esac ;;
    sort)
      short_plain=bdfgGhiMnRrsuVzcCm$digits short_value=ktS
      long_plain=' --reverse --unique --numeric-sort --general-numeric-sort --ignore-case --version-sort --human-numeric-sort --month-sort --dictionary-order --ignore-leading-blanks --ignore-nonprinting --stable --check --merge --zero-terminated --random-sort '
      long_value=' --key --field-separator --buffer-size ' ;;
    uniq)
      short_plain=cdDiuz short_value=fsw
      long_plain=' --count --repeated --unique --ignore-case --all-repeated --group --zero-terminated '
      long_value=' --skip-fields --skip-chars --check-chars ' ;;
    wc) short_plain=clmwL long_plain=' --lines --words --bytes --chars --max-line-length ' ;;
    head | tail)
      short_plain=qvz$digits short_value=nc
      long_plain=' --quiet --silent --verbose --zero-terminated '
      long_value=' --lines --bytes ' ;;
    cat)
      short_plain=nbsEeTtvAu
      long_plain=' --number --number-nonblank --squeeze-blank --show-all --show-ends --show-tabs --show-nonprinting ' ;;
    ls)
      short_plain=1aAlhRdtSrFpinsgGoqxCmuUcLfk
      long_plain=' --all --almost-all --recursive --human-readable --directory --classify --color --reverse --size --inode --group-directories-first ' ;;
    cut)
      short_plain=szn short_value=dfcb
      long_plain=' --only-delimited --complement --zero-terminated '
      long_value=' --delimiter --fields --characters --bytes --output-delimiter ' ;;
    tr)
      short_plain=cdsC
      long_plain=' --complement --delete --squeeze-repeats --truncate-set1 ' ;;
    find)
      # find flags are whole words with a single dash; -exec, -execdir, -ok, -okdir, -delete, -fprint*, -fls stay out.
      long_plain=' -L -H -P -print -print0 -ls -not -o -a -and -or -prune -empty -depth -xdev -mount -follow -quit -true -false -readable -writable -executable -daystart -noleaf -nouser -nogroup '
      long_value=' -name -iname -path -ipath -wholename -iwholename -regex -iregex -lname -ilname -type -maxdepth -mindepth -size -mtime -atime -ctime -mmin -amin -cmin -newer -anewer -cnewer -newermt -user -group -perm -links -inum -samefile -uid -gid -used -fstype -regextype -printf ' ;;
    *) return 1 ;;
  esac
}

# True when the pipe segment $1 is one read-only command: a program from the allowlist with only flags that
# set_flag_allowlist lists for it. Flags are read as a person types them: grouped short flags (-inC3), a short flag
# with its value attached or in the next word (-C3, -C 3), a long flag with =value or its value in the next word.
is_read_only_segment() {
  local words=() word unquoted_token cluster cluster_letter index flag_name operand_count=0 is_value_next=false are_options_done=false
  local open_quote='' word_index word_letter is_inside_quotes
  local short_plain short_value long_plain long_value flag_program
  read -ra words <<< "$1"
  set_flag_allowlist "${words[0]:-}" "${words[1]:-}" || return 1
  [ "${words[0]}" != git ] || words=("${words[@]:1}")
  for word in "${words[@]:1}"; do
    # A word that starts inside an open quote is the rest of a quoted string: text, never a flag or a `--`.
    is_inside_quotes=false
    [ -z "$open_quote" ] || is_inside_quotes=true
    for ((word_index = 0; word_index < ${#word}; word_index++)); do
      word_letter=${word:word_index:1}
      if [ -n "$open_quote" ]; then
        [ "$word_letter" != "$open_quote" ] || open_quote=''
      elif [ "$word_letter" = "'" ] || [ "$word_letter" = '"' ]; then
        open_quote=$word_letter
      fi
    done
    ! $is_inside_quotes || continue
    unquoted_token=${word//[\'\"]/}
    if $is_value_next; then is_value_next=false; continue; fi
    if $are_options_done; then operand_count=$((operand_count + 1)); continue; fi
    case "$unquoted_token" in
      --) are_options_done=true ;;
      -?*)
        if [ "$flag_program" = find ] || [[ "$unquoted_token" == --* ]]; then
          flag_name=${unquoted_token%%=*}
          [ "$flag_program" != find ] || flag_name=$unquoted_token
          if [[ "$long_plain" == *" $flag_name "* ]]; then :
          elif [[ "$long_value" == *" $flag_name "* ]]; then [[ "$unquoted_token" == *=* && "$flag_program" != find ]] || is_value_next=true
          else return 1; fi
        else
          cluster=${unquoted_token#-}
          for ((index = 0; index < ${#cluster}; index++)); do
            cluster_letter=${cluster:index:1}
            if [[ "$short_plain" == *"$cluster_letter"* ]]; then continue; fi
            if [[ "$short_value" == *"$cluster_letter"* ]]; then
              [ $((index + 1)) -lt ${#cluster} ] || is_value_next=true
              break
            fi
            return 1
          done
        fi ;;
      *) operand_count=$((operand_count + 1)) ;;
    esac
  done
  # uniq INPUT OUTPUT writes OUTPUT.
  [ "$flag_program" != uniq ] || [ "$operand_count" -le 1 ]
}

# True when the search command $1 writes nothing: its pipe segments (split on a | outside quotes) are each read-only,
# and it has no ; & < > outside quotes, no backtick and no $(.
is_read_only_search() {
  local command_text=$1 segment='' char quote='' index segments=()
  # shellcheck disable=SC2016
  case "$command_text" in *'`'* | *'$('*) return 1 ;; esac
  for ((index = 0; index < ${#command_text}; index++)); do
    char=${command_text:index:1}
    if [ -n "$quote" ]; then
      [ "$char" != "$quote" ] || quote=''
      segment+=$char
      continue
    fi
    case "$char" in
      "'" | '"') quote=$char; segment+=$char ;;
      ';' | '&' | '<' | '>') return 1 ;;
      '|') segments+=("$segment"); segment='' ;;
      *) segment+=$char ;;
    esac
  done
  [ -z "$quote" ] || return 1
  segments+=("$segment")
  for segment in "${segments[@]}"; do
    is_read_only_segment "$segment" || return 1
  done
}

# Checks the evidence of box $1 (a number, or trivial-existing, trivial-scope): $2 is its text, $3 is yes when a
# search on it is run again.
check_evidence() {
  local label=$1 text=$2 rerun=$3 reason search_command claimed actual token path line_number file_lines found_location=false
  if [ "$label" -eq "$label" ] 2>/dev/null; then label="§SH$label"; fi
  case "$text" in
    '') note_problem "$label: the evidence is empty"; return ;;
    [Nn]/[Aa]) note_problem "$label: a bare n/a is not evidence: write n/a: <why it does not apply, $min_na_words or more words>"; return ;;
    [Nn]/[Aa]:*)
      reason=${text#*:}
      if [ "$(printf '%s' "$reason" | wc -w | tr -d ' ')" -lt "$min_na_words" ]; then note_problem "$label: n/a needs a reason of $min_na_words or more words, got: $text"; fi
      return ;;
    search:*)
      if ! [[ "$text" =~ ^search:[[:space:]]*(.+)[[:space:]]+(=\>|-\>)[[:space:]]*([0-9]+)[[:space:]]+hits?[[:space:]]*$ ]]; then
        note_problem "$label: a search reads \"search: <command> => <n> hits\", got: $text"
        return
      fi
      search_command=${BASH_REMATCH[1]}
      claimed=${BASH_REMATCH[3]}
      [ "$rerun" = yes ] || return 0
      if ! is_read_only_search "$search_command"; then
        note_problem "$label: the search is not read-only (start each part with rg, grep, ls, wc, find, git ls-files, git grep or git log; no ; & > < or command substitution): $search_command"
        return
      fi
      actual=$(cd "$root" && bash -c "$search_command" 2>/dev/null < /dev/null | grep -c . || true)
      [ "$actual" = "$claimed" ] || note_problem "$label: run again from the repo root, the search gives $actual hits, not the $claimed claimed: $search_command"
      return ;;
  esac
  while IFS= read -r token; do
    [ -n "$token" ] || continue
    found_location=true
    path=${token%:*}
    line_number=${token##*:}
    case "$path" in /*) ;; *) path=$root/$path ;; esac
    if [ ! -f "$path" ]; then note_problem "$label: $token cites a file that does not exist"; continue; fi
    file_lines=$(wc -l < "$path" | tr -d ' ')
    if [ "$line_number" -lt 1 ] || [ "$line_number" -gt "$((file_lines + 1))" ]; then note_problem "$label: $token cites a line the file does not have ($file_lines lines)"; fi
  done < <(printf '%s' "$text" | grep -Eo '[A-Za-z0-9_./~-]+/[A-Za-z0-9_.-]+:[0-9]+|[A-Za-z0-9_-]+\.[A-Za-z0-9]+:[0-9]+' || true)
  if $found_location; then return 0; fi
  grep -Eq '[0-9]' <<< "$text" || note_problem "$label: evidence is a search with its hit count, a path:line, a number or n/a: <reason>, got: $text"
}

while IFS=$'\t' read -r evidence_label evidence_text; do
  rerun=no
  case "$evidence_label" in 2 | trivial-existing) rerun=yes ;; esac
  check_evidence "$evidence_label" "$evidence_text" "$rerun"
done < "$evidence_file"

# The wheel line (L13): a shape that is not trivial says what the whole change does in plain words and what was
# searched for something that already does that job, before any code.
if ! head -n 1 "$shape_file" | grep -qi '^trivial:'; then
  wheel_line=$(grep -m 1 -E '^[[:space:]]*- wheel:' "$shape_file" || true)
  if [ -z "$wheel_line" ]; then
    note_problem "wheel: no \"- wheel: <what the whole change does, in plain words> | searched: <what> => <n> hits | verdict: <what each hit is>\" line: ask what already does this whole job (a route, a library, a component) before the shapes"
  else
    wheel_text=${wheel_line#*wheel:}
    IFS='|' read -r wheel_job wheel_searched wheel_verdict wheel_rest <<< "$wheel_text"
    wheel_job=${wheel_job#"${wheel_job%%[![:space:]]*}"}
    lacks_search_count=0
    grep -qE '^[[:space:]]*searched:[[:space:]]*.+[0-9]' <<< "${wheel_searched:-}" || lacks_search_count=1
    lacks_verdict_words=0
    grep -qE '^[[:space:]]*verdict:[[:space:]]*\S+( \S+){2,}' <<< "${wheel_verdict:-}" || lacks_verdict_words=1
    if [ -n "${wheel_rest:-}" ] || [ "$lacks_search_count" = 1 ] || [ "$lacks_verdict_words" = 1 ]; then
      note_problem "wheel: the line reads \"- wheel: <job> | searched: <what> => <n> hits | verdict: <three or more words>\", got: $wheel_line"
    elif [ "$(wc -w <<< "$wheel_job" | tr -d ' ')" -lt 5 ] || grep -qE '`|[a-z][A-Z]|[A-Za-z]_[A-Za-z]|[A-Za-z]\(\)|[A-Za-z]+\.(rb|py|js|jsx|ts|tsx|go|java|kt|json|ya?ml|sh|erb)([^A-Za-z]|$)|[A-Za-z]/[A-Za-z]' <<< "$wheel_job"; then
      note_problem "wheel: the job is five or more words in plain words, with no identifiers, file names or paths, got:$wheel_job"
    fi
  fi
fi

# The plan (approval, paths, steps) is graded where the guards read it: process-plan.sh in kc-process.
if plan_root=$(kit_plugin_root kc-process 2>/dev/null) && [ -f "$plan_root/scripts/process-plan.sh" ]; then
  while IFS= read -r plan_problem; do
    [ -z "$plan_problem" ] || note_problem "plan: $plan_problem"
  done < <(bash "$plan_root/scripts/process-plan.sh" check "$shape_file" || true)
fi

# A fix after a review finding (step 9): a unit with two or more findings reopens the shape.
if [ -n "$findings_file" ]; then
  stacked_units=$(awk -F '\t' 'NF >= 1 && $1 != "" { count[tolower($1)]++ } END { for (unit in count) if (count[unit] >= 2) print unit }' "$findings_file" | grep -c . || true)
  if [ "$stacked_units" -gt 0 ]; then
    if head -n 1 "$shape_file" | grep -qi '^trivial:'; then
      note_problem "findings: $stacked_units unit(s) have two or more review findings, so the change is not trivial: write the shape and compare again"
    fi
    reopened=$(grep -cE '^[[:space:]]*- reopened:[^|]+\|[^|]+\|[[:space:]]*approval:[[:space:]]*"[^"]*[^"[:space:]]+[[:space:]]+[^"[:space:]]+[^"]*"' "$shape_file" || true)
    if [ "$reopened" -lt "$stacked_units" ]; then
      note_problem "findings: $stacked_units unit(s) have two or more review findings and the shape has $reopened reopened line(s): compare the shapes again and add one per unit, \"- reopened: <finding> | <what the shape now says> | approval: \"<the person's words>\"\""
    fi
  fi
fi
[ "$problems" -eq 0 ]

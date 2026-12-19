#!/usr/bin/env bash
# The mechanical half of the verification record, as a script: reads one review round's saved verdict
# blocks and fails with one line per problem, so a round is not sent back to an agent, three
# times, for things a script counts. It does not re-grade the diff or judge a finding.
#
# Usage: verify-topic-blocks.sh [--later-round] [--own-block [--stdin]] [--topics <a,b,...>] <round-dir> <repo-root>
#
#   --own-block   A topic reviewer checking its own block before it returns: the round's `SCOPE:` block and
#                 later-round receipt lines are the session's and are not asked for, so give it the topics
#                 graded (--topics) and a folder with review.diff, changed-files.txt, meta.env and
#                 verdicts/<topic>.txt. Every other check runs.
#   --stdin       With --own-block: the blocks come on stdin, so the reviewer writes nothing while the round's edit
#                 lock holds. The script splits them by `TOPIC:` line into its own temporary folder (removed on
#                 exit) beside copies of the round's review.diff, changed-files.txt and meta.env; the round folder
#                 needs no verdicts/ and is never written.
#   --topics      The topics the caller dispatched, instead of the list select-topics.sh prints: a
#                 caller that reviews a fix grades only the topics its findings touched.
#
#   <round-dir>   A round folder of a pass: verdicts/ (one file per topic block, the `SCOPE:` block,
#                 and for a later round `checklist.txt`), review.diff, changed-files.txt, meta.env.
#   <repo-root>   The repo the round reviewed; its history holds the head the blocks cite.
#   --later-round The round reviews only the fixes since the round before: no `SCOPE:` block is
#                 needed, and the lines `<n> fixes re-checked`, `<n> rewrites checked` and
#                 `<n> rename-only lines kept` (the last equal to what rename-only-lines.sh lists
#                 for review.diff) must be in verdicts/ (`checklist.txt`). No `QA:` line is asked
#                 for: QA runs once, after the review settles (code-review §G8).
#
# What it checks, each problem one line `<file>: <problem>`:
#   - a topic select-topics.sh lists for the round has no `TOPIC:` block;
#   - every citation `path:line@sha` resolves at the head (check-topic-citations.sh; a path that is
#     only a file's name is told where the file is);
#   - a sweep receipt `grepped <what>: <n> hits` is followed, in its box, by at least n distinct
#     `path:line` verdicts;
#   - `grepped dense expressions: <n> hits` (clarity §C13): n must equal what kc-handbook's
#     dense-expressions.sh finds in review.diff, each of those hits must be named `path:line` in the
#     box, and a diff with a hit must carry the receipt;
#   - a PASS or N/A box that states runtime or visual behaviour (how something renders, loads, fits or
#     behaves) by reasoning ("estimated", "by calculation", "should render", "would fit", "in theory")
#     with no screenshot or recording path, `measured <number>`, passed-test count, request line or
#     exit 0: the topic runs or measures it and cites that;
#   - a PASS box whose only evidence is that the code matches an existing pattern ("matches the
#     existing pattern", "follows the existing pattern"): nearby precedent is not the evaluation
#     (code-review SKILL.md: "Matches the existing pattern" is a yellow flag, not a pass);
#   - two verdict files carrying the same `REVIEWER: <dispatch id>`: one reviewer dispatch per topic;
#   - a box marked FAIL whose text opens with PASS or N/A, or marked PASS or N/A whose text opens
#     with FAIL;
#   - a correctness §B10 box (the whole class of a fixed bug) that sets a place aside as out of scope or for a
#     follow-up: the same bug elsewhere is a finding, or is said to be safe and why;
#   - a `PASSED:` or `NOT APPLICABLE:` line (the box ids that need no words) that holds anything but box ids, or an
#     id whose verdict in `BOXES:` or on the other line differs; each id on them counts as graded;
#   - a topic block missing a verdict for a box of its checklist (the kc-handbook skill of its name, or the
#     repo's .claude/review-conventions.md for project-conventions), or a box with no evidence (fewer
#     than three words saying what was checked and what was found);
#   - a topic's STATUS that its boxes contradict (PASS with a FAIL box, FAIL with none, PASS (N/A)
#     with a box that is not N/A), or no STATUS;
#   - a tagged claim, `pre-existing: path:line` (also `unchanged:`, `matches main:`, `moved:` in a box), names a line that is at
#     the base ref and not added by the diff; a block that says pre-existing with no tag fails;
#   - no `SCOPE:` block marking §G1 to §G5 once each, with a §G12 line naming every changed file (round 1);
#   - a round-1 `SCOPE:` block whose §G12 line does not name every changed file (read whole);
#   - when the diff changes a non-test source file (select-topics.sh prints QA=required) and the testing
#     topic is graded, its block has a line `tests: <command> exit 0`, in a box or on its own: a
#     missing line, or a non-zero exit, fails with "fix the test load first" (a test command that
#     errors on load is not a pass, and findings from a review whose tests never ran rest on nothing);
#   - the later-round lines above.
# A verification block that carries `SOURCE: verify-topic-blocks.sh` is this script's own output and
# is not read back as a topic block.
# When it passes it also removes the round's edit lock (<round-dir>/review.lock, review-lock.sh start), unless
# --own-block, after a content check: when the repo's files differ from what review-lock.sh start recorded (a
# script wrote them past the edit guard), the lock is lifted, the round's result is void and the script exits 1
# naming the files.
#
# Prints the problems and exits 1; when there are none, prints a `TOPIC: verification` block in the
# shape ready-receipt.sh reads, with what it checked as evidence, and exits 0. Exits 2 on a usage
# error. What it leaves to a reader (is each trigger group's receipt there, is a library claim
# cited, was a finding defended with a run) is in the block's SOURCE line.
set -euo pipefail

# Byte-wise for the whole script, sed and awk alike: a verdict copied from a terminal can hold a byte that
# is not valid in the session's locale, and a multibyte sed or awk then stops on it ("illegal byte sequence").
export LC_ALL=C
script_name=$(basename "$0")
# A command that fails under set -e names itself, so the script never stops with no word of why.
trap 'echo "$script_name: stopped at line $LINENO (exit $?) on: $BASH_COMMAND" >&2' ERR
scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
# shellcheck source=lib/location.sh
. "$scripts_dir/lib/location.sh"
# shellcheck source=lib/box-id.sh
. "$scripts_dir/lib/box-id.sh"
usage() {
  echo "usage: $script_name [--later-round] [--own-block [--stdin]] [--topics <a,b,...>] <round-dir> <repo-root>" >&2
  exit 2
}

is_later_round=false
is_own_block=false
is_stdin=false
topics_override=""
while [ "$#" -gt 2 ]; do
  case "$1" in
    --later-round) is_later_round=true; shift ;;
    --own-block) is_own_block=true; shift ;;
    --stdin) is_stdin=true; shift ;;
    --topics) [ "$#" -gt 3 ] || usage; topics_override=$2; shift 2 ;;
    *) usage ;;
  esac
done
[ "$#" -eq 2 ] || usage
! $is_stdin || $is_own_block || usage
round_dir=$1
repo_root=$2
$is_stdin || [ -d "$round_dir/verdicts" ] || { echo "$script_name: no $round_dir/verdicts" >&2; exit 2; }
for required in review.diff changed-files.txt meta.env; do
  [ -f "$round_dir/$required" ] || { echo "$script_name: no $round_dir/$required" >&2; exit 2; }
done
stdin_round=""
if $is_stdin; then
  # The blocks on stdin, one verdicts/<topic>.txt each, in a folder of the script's own.
  # shellcheck source=lib/work-dir.sh
  . "$scripts_dir/lib/work-dir.sh"
  stdin_round=$(kc_review_work_dir "$round_dir/review.diff")
  mkdir "$stdin_round/verdicts"
  cp "$round_dir/review.diff" "$round_dir/changed-files.txt" "$round_dir/meta.env" "$stdin_round/"
  awk -v dir="$stdin_round/verdicts" '/^TOPIC:/ { topic = $2; gsub(/[^A-Za-z0-9_-]/, "", topic); out = dir "/" topic ".txt" } out != "" { print > out }' || true
  round_dir=$stdin_round
fi
head_sha=$(sed -nE "s/^HEAD_SHA='?([0-9a-f]{40})'?$/\1/p" "$round_dir/meta.env" | head -n 1)
[ -n "$head_sha" ] || { echo "$script_name: $round_dir/meta.env names no HEAD_SHA" >&2; exit 2; }
git -C "$repo_root" cat-file -e "$head_sha^{commit}" 2>/dev/null || { echo "$script_name: $head_sha is not a commit in $repo_root" >&2; exit 2; }
# A working-tree round (gather-review.sh --worktree) reviewed content HEAD may not hold yet: its
# citations are looked up in the tree it read (meta.env TREE), not in the head commit.
citation_tree_args=()
if grep -Eq "^MODE='?worktree'?$" "$round_dir/meta.env"; then
  round_tree=$(sed -nE "s/^TREE='?([0-9a-f]{40})'?$/\1/p" "$round_dir/meta.env" | head -n 1)
  [ -n "$round_tree" ] || { echo "$script_name: $round_dir/meta.env has MODE=worktree and names no TREE" >&2; exit 2; }
  citation_tree_args=(--tree "$round_tree")
fi

# shellcheck source=lib/work-dir.sh
. "$scripts_dir/lib/work-dir.sh"
work=$(kc_review_work_dir "$round_dir/review.diff")
trap 'rm -rf "$work" "$stdin_round"' EXIT
problems=$work/problems.txt
facts=$work/facts.txt
: > "$problems"
: > "$facts"
problem() { printf '%s\n' "$1" >> "$problems"; }

# The files to read: every verdict file but this script's own earlier output.
files=()
for verdict_file in "$round_dir"/verdicts/*; do
  [ -f "$verdict_file" ] || continue
  grep -q '^SOURCE: verify-topic-blocks.sh' "$verdict_file" && continue
  files+=("$verdict_file")
done
[ "${#files[@]}" -gt 0 ] || { problem "verdicts/: no verdict blocks"; }

# Per file: block, box and sweep checks. Prints `P<TAB>problem`, `G<TAB>topic` (a block seen),
# `B<TAB>id` (a SCOPE box), `K<TAB>kind` (SCOPE block seen, a box, a sweep, a topic block checked).
read_blocks() {
  # Byte-wise: a verdict copied from a terminal can hold a byte that is not valid in the session's
  # locale, and a multibyte awk then stops on it.
  # Three words is the shortest evidence that names what was checked and what was found ("read every name").
  LC_ALL=C awk -v file="$(basename "$1")" -v MIN_EVIDENCE_WORDS=3 -v location_pattern="$LOCATION_PATTERN_FOR_AWK" -v box_id_pattern="$BOX_ID_PATTERN" '
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    function say(text) { printf "P\t%s: %s\n", file, text }
    function count_locations(text,   rest, seen, total, location) {
      rest = text; total = 0
      while (match(rest, location_pattern)) {
        location = substr(rest, RSTART, RLENGTH)
        rest = substr(rest, RSTART + RLENGTH)
        if (!(location in seen)) { seen[location] = 1; total++ }
      }
      return total
    }
    function check_sweeps(id, text,   rest, hit, count, after, next_sweep, segment, shown) {
      rest = text
      while (match(rest, "(grepped|checked) [^:]+:[[:space:]]*[0-9]+ hits?")) {
        hit = substr(rest, RSTART, RLENGTH)
        after = substr(rest, RSTART + RLENGTH)
        count = hit; sub(/^.*:[[:space:]]*/, "", count); count = count + 0
        label = hit; sub(/^(grepped|checked) /, "", label); sub(/:.*$/, "", label)
        next_sweep = match(after, "(grepped|checked) [^:]+:[[:space:]]*[0-9]+ hits?") ? RSTART : length(after) + 1
        segment = substr(after, 1, next_sweep - 1)
        printf "K\tsweep\n"
        flat = segment; gsub(/[\t\n]/, " ", flat); printf "D\t%s\t%s\t%d\t%s\n", file, label, count, flat
        if (count > 0) {
          shown = count_locations(segment)
          if (shown < count) say(name ": " id ": \"" hit "\" has " shown " per-hit verdict(s) with a path:line; every hit gets its own, in the box")
        }
        rest = substr(after, next_sweep)
      }
    }
    # True when text states how something renders, loads, looks or behaves from reasoning, with no
    # capture path, no "measured <number>", no passed-test count, no request line and no exit 0
    # beside it. The phrase found is left in reasoning_phrase.
    function is_unrun_behaviour_claim(text,   lower, mentions_behaviour_term) {
      lower = tolower(text)
      mentions_behaviour_term = (lower ~ /(layout|width|height|viewport|[0-9]px|overflow|clip|align|spacing|margin|padding|breakpoint|column|screen|responsive|visual|pixel|wrap|fit|wide|narrow|scroll|render|display|load|latency|response time|behave|appears?|looks?)/)
      if (!mentions_behaviour_term) return 0
      if (lower ~ /[A-Za-z0-9_\/-]+\.(png|jpe?g|gif|webp|mp4|mov|webm)([^A-Za-z0-9]|$)/) return 0
      if (lower ~ /measured[^0-9]{0,30}[0-9]/) return 0
      if (lower ~ /[0-9]+ passed|exit(ed)?( code)? 0|(get|post|put|patch|delete) [^ ]+ [1-5][0-9][0-9]/) return 0
      if (match(lower, /(should|will|would|shouldn.t|wouldn.t) (still )?(render|fit|look|display|show|appear|wrap|align|overflow|not overflow|not clip|load|behave)|by (my )?calculation|calculated by hand|computed by hand|on paper|in theory|presumably|(^|[^a-z])(estimated|estimate|estimating)([^a-z]|$)/)) { reasoning_phrase = substr(lower, RSTART, RLENGTH); return 1 }
      return 0
    }
    # True when the box text, once the existing-pattern phrase and filler are taken out, says nothing
    # else: no path:line, no other checked fact. "Matches the existing pattern in a.rb:3" is still
    # pattern-only; "read every call, none casts; matches the existing pattern" is not.
    function is_pattern_only_evidence(text,   lower, rest) {
      lower = tolower(text)
      if (lower !~ /(match(es|ing)?|follow(s|ing)?|same as|like|copies|mirrors|consistent with) (an |the )?existing (code )?pattern|^existing pattern/) return 0
      rest = lower
      gsub(/[A-Za-z0-9_.\/-]+:l?[0-9]+(@[0-9a-f]+)?/, " ", rest)
      gsub(/(it |this |the code |the diff |new code )?(match(es|ing)?|follow(s|ing)?|same as|like|copies|mirrors|consistent with) (an |the )?existing (code )?pattern( in( the)?( codebase| repo| file)?)?/, " ", rest)
      gsub(/(^|[^a-z])existing pattern([^a-z]|$)/, " ", rest)
      gsub(/(^|[^a-z])(in|at|see|ok|fine|so|and|the|a|an|as|it|is|pass(es)?|kept|keep)([^a-z]|$)/, " ", rest)
      gsub(/[^a-z]+/, " ", rest)
      return (split(rest, leftover_words, " ") < MIN_EVIDENCE_WORDS)
    }
    # One U line per box or finding bullet of a topic block: file, topic, kind, verdict, flattened text.
    function emit_unit(unit_kind, unit_verdict, unit_id, unit_text,   flat) {
      if (kind != "topic") return
      flat = unit_id " " unit_text; gsub(/[\t\n]/, " ", flat)
      printf "U\t%s\t%s\t%s\t%s\t%s\n", file, name, unit_kind, unit_verdict, flat
    }
    function flush_finding() {
      if (!in_finding) return
      in_finding = 0
      if (finding_text !~ /^[[:space:]]*(none|None)/) emit_unit("finding", "FAIL", "", finding_text)
    }
    function flush_box(   lead) {
      if (!in_box) return
      in_box = 0
      printf "K\tbox\n"
      emit_unit("box", box_verdict, box_id, box_text)
      lead = trim(box_text)
      if (box_verdict == "FAIL") { fails++; fail_ids = fail_ids (fail_ids == "" ? "" : ", ") box_id }
      if (box_verdict == "PASS") passes++
      if (box_verdict == "N/A") nas++
      if (box_verdict == "FAIL" && lead ~ /^(PASS|passes|N\/A)([^A-Za-z]|$)/) say(name ": " box_id " is marked FAIL but its text says " substr(lead, 1, 12))
      if (box_verdict != "FAIL" && lead ~ /^(FAIL|fails)([^A-Za-z]|$)/) say(name ": " box_id " is marked " box_verdict " but its text says " substr(lead, 1, 12))
      if (box_verdict == "PASS" && is_pattern_only_evidence(box_text)) say(name ": " box_id " passes on \"matches an existing pattern\" alone: a nearby precedent is not the evaluation; grade the code against the rule itself and say what was checked and found")
      if (box_verdict != "FAIL" && is_unrun_behaviour_claim(box_text)) say(name ": " box_id " states behaviour it did not run or measure (\"" trim(reasoning_phrase) "\"): run or measure it (in the running app for what a person sees, a test or a request otherwise) and cite the screenshot or recording path, the passed-test count, the request line or the value (measured 412px wide at 1920)")
      if (kind == "scope") printf "B\t%s\n", box_id
      if (kind == "topic") { printf "I\t%s\t%s\n", name, box_id; note_verdict(box_id, box_verdict) }
      if (split(lead, evidence_words, /[[:space:]]+/) < MIN_EVIDENCE_WORDS) say(name ": " box_id " has no evidence: say what was checked and what was found")
      check_sweeps(box_id, box_text)
      if (is_class_box(box_id) && is_scoped_out(box_text)) say(name ": " box_id " leaves a place with the same cause as out of scope (\"" scope_phrase "\"): the same bug elsewhere is never out of scope. Make it a finding, or say why that place does not have the bug")
    }
    # The box that asks for the whole class of a fixed bug (correctness §B10).
    function is_class_box(id) { return name == "correctness" && id ~ /^(§)?B10([^0-9]|$)/ }
    # True when text sets a place aside by scope or for later, not because it is safe; the words are left in scope_phrase.
    # "outside the diff" also says where a place is, so it counts only when nothing says the place is safe.
    function is_scoped_out(text,   lower) {
      lower = tolower(text)
      if (!match(lower, /(not in|out of|outside|beyond)[ -]+(the |this )?scope([^a-z]|$)|out-of-scope|follow-?up|(separate|another|later) (pr|pull request|ticket|change|task)/)) {
        if (lower ~ /(^|[^a-z])(safe|unaffected|not affected|correct there)([^a-z]|$)/ && lower !~ /(not|isn.t) safe/) return 0
        if (!match(lower, /(not in|out of|outside|beyond)[ -]+(the |this )?(change|ticket|diff|pr)([^a-z]|$)/)) return 0
      }
      scope_phrase = trim(substr(lower, RSTART, RLENGTH)); sub(/[^a-z]+$/, "", scope_phrase)
      return 1
    }
    # Counts each id of a PASSED: or NOT APPLICABLE: line as a graded box. Anything that is not an id is a problem:
    # a range or "the rest" would pass rules nobody named.
    function read_short_list(text,   ids, total, i, id) {
      total = split(text, ids, /[,[:space:]]+/)
      for (i = 1; i <= total; i++) {
        id = ids[i]
        if (id == "" || id == "none") continue
        if (id !~ ("^(§)?" box_id_pattern "$")) { say(name ": \"" id "\" on the " (in_short_list == "PASS" ? "PASSED:" : "NOT APPLICABLE:") " line is not a box id: name each box"); continue }
        if (is_class_box(id) && in_short_list == "PASS") say(name ": " id " is on the PASSED: line: grade it in BOXES:, naming the cause, the search run and a verdict per hit")
        note_verdict(id, in_short_list)
        printf "K\tbox\n"
        printf "I\t%s\t%s\n", name, id
        if (in_short_list == "PASS") passes++
        else nas++
      }
    }
    # A box has one verdict: an id on a short line and in BOXES:, or on both short lines, must agree.
    function note_verdict(id, verdict,   key) {
      key = id; sub(/^§/, "", key); if (match(key, "^" box_id_pattern)) key = substr(key, 1, RLENGTH)
      if ((block_number, key) in verdict_of && verdict_of[block_number, key] != verdict) say(name ": " id " is both " verdict_of[block_number, key] " and " verdict ": give it one verdict")
      verdict_of[block_number, key] = verdict
    }
    # Starts a topic or scope block: its kind, name and status, with the counters at zero.
    function reset_block(block_kind, block_name, block_status) {
      kind = block_kind; name = block_name; status = block_status; block_number++; in_short_list = ""
      fails = 0; passes = 0; nas = 0; fail_ids = ""; in_findings = 0; in_finding = 0
    }
    function flush_block() {
      flush_box()
      flush_finding()
      in_findings = 0
      if (kind == "") return
      if (kind == "topic") {
        printf "G\t%s\n", name
        printf "K\tblock\n"
        if (status == "") say("TOPIC: " name " has no STATUS: line")
        else if (status == "PASS" && fails > 0) say("TOPIC: " name " says STATUS: PASS but " fails " box(es) are FAIL (" fail_ids ")")
        else if (status == "FAIL" && fails == 0) say("TOPIC: " name " says STATUS: FAIL but no box is FAIL")
        else if (status == "PASS (N/A)" && passes + fails > 0) say("TOPIC: " name " says STATUS: PASS (N/A) but a box is not N/A")
      } else printf "K\tscope\n"
      kind = ""
    }
    /^[[:space:]]*```/ { next }
    /^TOPIC:/ { flush_block(); topic_name = trim(substr($0, length("TOPIC:") + 1)); reset_block("topic", topic_name, ""); sub(/[[:space:]]*\([^()]*\)$/, "", name); in_boxes = 0; next }
    /^SCOPE:/ { flush_block(); reset_block("scope", "SCOPE", "-"); in_boxes = 1; next }
    kind == "" { next }
    # A testing block line saying tests: COMMAND exit N, the run the findings rest on.
    kind == "topic" && name == "testing" && match($0, /tests:[[:space:]]+[^[:space:]].* exit [0-9]+/) {
      tests_line = substr($0, RSTART, RLENGTH); gsub(/\t/, " ", tests_line)
      tests_code = tests_line; sub(/^.* exit /, "", tests_code)
      printf "T\t%s\t%s\n", tests_code, tests_line
    }
    /^STATUS:/ { flush_box(); flush_finding(); in_findings = 0; in_short_list = ""; status = trim(substr($0, 8)); next }
    /^BOXES:/ { flush_box(); flush_finding(); in_findings = 0; in_boxes = 1; in_short_list = ""; next }
    /^FINDINGS:/ { flush_box(); in_boxes = 0; in_findings = 1; in_short_list = ""; next }
    # The short lines: PASSED: and NOT APPLICABLE: list box ids whose verdict needs no words of its own.
    kind == "topic" && /^(PASSED|NOT APPLICABLE):/ {
      flush_box(); flush_finding(); in_findings = 0; in_boxes = 0
      in_short_list = ($0 ~ /^PASSED:/) ? "PASS" : "N/A"
      list_text = $0; sub(/^[A-Z ]+:/, "", list_text); read_short_list(list_text)
      next
    }
    in_short_list != "" && /^[[:space:]]+[^[:space:]]/ { read_short_list($0); next }
    in_findings && /^[[:space:]]*- / { flush_finding(); in_finding = 1; finding_text = $0; sub(/^[[:space:]]*- /, "", finding_text); next }
    in_findings && in_finding && /^[[:space:]]+[^[:space:]]/ { finding_text = finding_text " " trim($0); next }
    in_boxes && /^[[:space:]]*- \[(PASS|FAIL|N\/A)\]/ {
      flush_box()
      line = $0
      sub(/^[[:space:]]*- \[/, "", line)
      box_verdict = substr(line, 1, index(line, "]") - 1)
      rest = substr(line, index(line, "]") + 1)
      colon = index(rest, ":")
      if (colon) { box_id = trim(substr(rest, 1, colon - 1)); box_text = trim(substr(rest, colon + 1)) }
      else { box_id = trim(rest); box_text = "" }
      in_box = 1
      next
    }
    in_box && (/^[[:space:]]+[^[:space:]]/ || /^\|/) { box_text = box_text " " trim($0); next }
    END { flush_block() }
  ' "$1"
}

for verdict_file in "${files[@]+"${files[@]}"}"; do
  read_blocks "$verdict_file" >> "$work/awk.txt"
done
[ ! -f "$work/awk.txt" ] || sed -n 's/^P\t//p' "$work/awk.txt" >> "$problems"
count_kind() { { grep -c "^K	$1$" "$work/awk.txt" 2>/dev/null || true; } | head -n 1; }
block_count=$(count_kind block)
box_count=$(count_kind box)
sweep_count=$(count_kind sweep)
: "${block_count:=0}" "${box_count:=0}" "${sweep_count:=0}"

# The topics select-topics.sh lists for this round each have a block.
select_args=()
$is_later_round && select_args+=(--later-round)
topic_report=$(bash "$scripts_dir/select-topics.sh" "${select_args[@]+"${select_args[@]}"}" "$round_dir/review.diff" "$round_dir/changed-files.txt" "$repo_root")
topics=$(printf '%s\n' "$topic_report" | sed -n 's/^TOPICS=//p')
git -C "$repo_root" cat-file -e "$head_sha:.claude/review-conventions.md" 2>/dev/null || topics=${topics/,project-conventions/}
[ -z "$topics_override" ] || topics=$topics_override
for topic in ${topics//,/ }; do
  if ! { [ -f "$work/awk.txt" ] && grep -q "^G	$topic$" "$work/awk.txt"; }; then
    problem "verdicts/: no TOPIC: $topic block"
  fi
done

# True when <text> names <path>:<line> or <path>:L<line> as a whole token: no name character
# before the path and no digit after the line, and every character of the path taken literally.
# Given a <field> (`conditions:`), that mention's verdict, the text up to the next path:line, must also name it.
is_location_named() {
  KC_TEXT=$1 awk -v path="$2" -v line="$3" -v field="${4-}" '
    BEGIN {
      text = ENVIRON["KC_TEXT"]
      for (use_marker = 0; use_marker <= 1; use_marker++) {
        needle = path ":" (use_marker ? "L" : "") line
        offset = 0
        while ((at = index(substr(text, offset + 1), needle)) > 0) {
          start = offset + at
          offset = start
          before = (start > 1) ? substr(text, start - 1, 1) : " "
          after = substr(text, start + length(needle), 1)
          if (before ~ /[A-Za-z0-9_.\/-]/ || after ~ /[0-9]/) continue
          if (field == "") exit 0
          verdict = substr(text, start + length(needle))
          if (match(verdict, /[A-Za-z0-9_.\/-]+:L?[0-9]+/)) verdict = substr(verdict, 1, RSTART - 1)
          if (index(verdict, field) > 0) exit 0
        }
      }
      exit 1
    }'
}

# True when the verdict <text> gives <path>:<line>, named as a whole token, carries <field>.
is_field_in_verdict() {
  is_location_named "$1" "$2" "$3" "$4"
}

# Every sweep a kc-handbook topic lists (`- \`<script>.sh\` (§<id>) ... Receipt: \`grepped <label>: N hits\``, or
# `checked <label>`) is run again over review.diff for each topic graded this round. The receipt's
# count must be what the script finds, and every hit it lists is named, as path:line, in the
# receipt's box; a sweep line that says `Per hit: \`<field>:\`` also needs that field in each hit's
# verdict (who may act and where each condition is held, for a request surface). A receipt is required once the script finds a hit: a box that says "none" or lists
# only what the diff got right, with the search never run, is how a missed reuse or copy passes. A
# repo whose kc-handbook has no such script is not held to it.
conventions_root=$(kit_plugin_root kc-handbook || true)
[ -d "$conventions_root/skills" ] || conventions_root=""
# Prints `topic<TAB>box<TAB>verb<TAB>label<TAB>script-path<TAB>per-hit field` per diff sweep the graded
# topics list (the field is `-` when the sweep asks for none).
# shellcheck disable=SC2016 # the patterns match Markdown backticks, not shell expansions
list_sweeps() {
  local skill_file topic line script_name sweep_box receipt_verb receipt_label script_path hit_field
  for topic in $(printf '%s' "$topics" | tr ',' ' '); do
    skill_file=$conventions_root/skills/$topic/SKILL.md
    [ -f "$skill_file" ] || continue
    while IFS= read -r line; do
      script_name=$(printf '%s' "$line" | sed -nE 's/^- `([a-z0-9-]+\.sh)`.*/\1/p')
      sweep_box=$(printf '%s' "$line" | sed -nE 's/^- `[a-z0-9-]+\.sh` \((§[A-Z]+[0-9]+)[,)].*/\1/p')
      receipt_verb=$(printf '%s' "$line" | sed -nE 's/.*Receipt: `(grepped|checked) ([^:`]+): N hits`.*/\1/p')
      receipt_label=$(printf '%s' "$line" | sed -nE 's/.*Receipt: `(grepped|checked) ([^:`]+): N hits`.*/\2/p')
      hit_field=$(printf '%s' "$line" | sed -nE 's/.*Per hit: `([a-z-]+:)`.*/\1/p')
      [ -n "$script_name" ] && [ -n "$receipt_label" ] || continue
      script_path=$(find "$conventions_root/skills" -path "*/scripts/$script_name" -type f 2>/dev/null | head -n 1)
      [ -n "$script_path" ] || continue
      printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$topic" "${sweep_box:-its box}" "$receipt_verb" "$receipt_label" "$script_path" "${hit_field:--}"
    done < <(grep -E '^- `[a-z0-9-]+\.sh`.*Receipt: `' "$skill_file" || true)
  done
}
# Runs one sweep over review.diff, with the repo when its usage takes one.
run_sweep() {
  if grep -m 1 '^# Usage' "$1" | grep -q 'repo-root'; then
    bash "$1" "$round_dir/review.diff" "$repo_root" 2>/dev/null || true
  else
    bash "$1" "$round_dir/review.diff" 2>/dev/null || true
  fi
}
if [ -n "$conventions_root" ]; then
  while IFS=$'\t' read -r sweep_topic sweep_box sweep_verb sweep_label sweep_script sweep_hit_field; do
    sweep_name=$(basename "$sweep_script")
    sweep_hits=$(run_sweep "$sweep_script" | grep -E '^[^:]+:[0-9]+: ' || true)
    # A sweep can report several hits at one line (a near copy of two files); a receipt counts lines.
    sweep_count=$(printf '%s' "$sweep_hits" | cut -d: -f1,2 | sort -u | grep -c . || true)
    sweep_receipts=0
    if [ -f "$work/awk.txt" ]; then
      while IFS=$'\t' read -r _ receipt_file receipt_label receipt_count receipt_text; do
        [ "$receipt_label" = "$sweep_label" ] || continue
        sweep_receipts=$((sweep_receipts + 1))
        if [ "$receipt_count" -ne "$sweep_count" ]; then
          problem "$receipt_file: \"$sweep_verb $sweep_label: $receipt_count hits\" but $sweep_name finds $sweep_count in review.diff; every hit gets its own verdict"
          continue
        fi
        while IFS= read -r hit_line; do
          [ -n "$hit_line" ] || continue
          hit_location=$(printf '%s' "$hit_line" | sed -E 's/^([^:]+:[0-9]+): .*$/\1/')
          is_location_named "$receipt_text" "${hit_location%:*}" "${hit_location##*:}" \
            || problem "$receipt_file: $sweep_label hit $hit_location has no verdict of its own (path:line) in the receipt's box"
          [ "$sweep_hit_field" = - ] || is_field_in_verdict "$receipt_text" "${hit_location%:*}" "${hit_location##*:}" "$sweep_hit_field" \
            || problem "$receipt_file: $sweep_label hit $hit_location has no $sweep_hit_field in its verdict ($sweep_topic $sweep_box)"
        done <<< "$sweep_hits"
      done < <(grep '^D	' "$work/awk.txt" || true)
    fi
    if [ "$sweep_count" -gt 0 ] && [ "$sweep_receipts" -eq 0 ]; then
      problem "verdicts/: $sweep_name finds $sweep_count hit(s) in review.diff but no \"$sweep_verb $sweep_label: $sweep_count hits\" receipt with a verdict per hit ($sweep_topic $sweep_box)"
    fi
  done < <(list_sweeps | sort -u)
fi

tests_ran_line=""
# The tests line (see the header): required while the testing topic is graded over a diff that changes source.
if grep -qx 'QA=required' <<< "$topic_report" && grep -q ',testing,' <<< ",$topics,"; then
  if [ -f "$work/awk.txt" ]; then
    while IFS=$'\t' read -r _ tests_code tests_text; do
      if [ "$tests_code" = 0 ]; then tests_ran_line=$tests_text
      else problem "TOPIC: testing: \"$tests_text\" did not pass: fix the test load or the failing tests first, run again, and record \"tests: <command> exit 0\""
      fi
    done < <(grep '^T	' "$work/awk.txt" || true)
  fi
  if grep -q '^G	testing$' "$work/awk.txt" 2>/dev/null && ! grep -q '^T	' "$work/awk.txt" 2>/dev/null; then
    problem "TOPIC: testing: no \"tests: <command> exit 0\" line, and the diff changes source: run the tests code-review Step 1 lists, fix any test that fails to load first, and record the command and its exit code in the testing block"
  fi
fi

# The simplicity topic answers each unit skeptic-units.sh lists with simplest, one caller and built-in, each with a
# reason that is not a stock phrase (skeptic-units.sh check-simplicity): a unit left out or answered "used by several
# callers" fails here, not in a reader's head.
if grep -q ',simplicity,' <<< ",$topics,"; then
  for verdict_file in "${files[@]+"${files[@]}"}"; do
    grep -q '^TOPIC:[[:space:]]*simplicity' "$verdict_file" || continue
    if ! simplicity_out=$(bash "$scripts_dir/skeptic-units.sh" check-simplicity "$verdict_file" "$round_dir/review.diff" "$repo_root" 2>&1); then
      while IFS= read -r simplicity_line; do
        [ -n "$simplicity_line" ] || continue
        problem "$(basename "$verdict_file"): $simplicity_line"
      done <<< "$(grep '^  ' <<< "$simplicity_out" || true)"
    fi
  done
fi

# Every box of a topic's checklist has a verdict (§V13): a topic that grades a few boxes and skips the
# rest passes nothing it skipped. A handbook topic's checklist is the kc-handbook skill of its name
# (KC_TOPIC_CHECKLIST_ROOT overrides the skills folder); project-conventions' is the repo's
# .claude/review-conventions.md at the head. A topic with no checklist found is not held to one.
checklist_root=${KC_TOPIC_CHECKLIST_ROOT:-${conventions_root:+$conventions_root/skills}}
required_box_count=0
# Prints the box ids of a checklist file, without their §, one per line.
list_checklist_ids() { { grep -oE "^- \\[ \\] (§)?$BOX_ID_PATTERN" "$1" || true; } | sed -E 's/^- \[ \] (§)?//' | sort -u; }
if [ -f "$work/awk.txt" ]; then
  while IFS= read -r graded_topic; do
    checklist_file=$work/checklist-$graded_topic.md
    if [ "$graded_topic" = project-conventions ]; then
      git -C "$repo_root" show "$head_sha:.claude/review-conventions.md" > "$checklist_file" 2>/dev/null || continue
    else
      [ -n "$checklist_root" ] && [ -f "$checklist_root/$graded_topic/SKILL.md" ] || continue
      cp "$checklist_root/$graded_topic/SKILL.md" "$checklist_file"
    fi
    list_checklist_ids "$checklist_file" > "$work/required.txt"
    [ -s "$work/required.txt" ] || problem "TOPIC: $graded_topic was graded, but its checklist has no box (- [ ] §X1 ...): the topic has nothing to grade; drop it from the round or give its skill a checklist"
    required_box_count=$((required_box_count + $(grep -c . "$work/required.txt" || true)))
    awk -F '\t' -v topic="$graded_topic" -v box_id_pattern="$BOX_ID_PATTERN" '$1 == "I" && $2 == topic { id = $3; sub(/^§/, "", id); if (match(id, "^" box_id_pattern)) print substr(id, 1, RLENGTH) }' "$work/awk.txt" | sort -u > "$work/graded.txt"
    missing_ids=$(comm -23 "$work/required.txt" "$work/graded.txt" | paste -sd ' ' -)
    [ -z "$missing_ids" ] || problem "TOPIC: $graded_topic has no verdict for $missing_ids: grade every box of its checklist (PASS or N/A saying what was checked and what was found, FAIL with path:line)"
  done < <(sed -n 's/^G\t//p' "$work/awk.txt" | sort -u)
fi

# What a verdict says about a line must hold at the base ref, and one line cannot be both clean and
# failing. Both read the U lines (a box or finding bullet of a topic block, with the locations it cites).
base_ref=$(sed -nE "s/^BASE='?([^' ]+)'?$/\1/p" "$round_dir/meta.env" | head -n 1)
git -C "$repo_root" cat-file -e "$base_ref^{commit}" 2>/dev/null || base_ref=""
# Every added line of review.diff as path:line (new-file numbering): the diff's own lines are new code.
list_added_locations "$round_dir/review.diff" > "$work/added-lines.txt"
: > "$work/locations.txt"
claim_location="$LOCATION_PATTERN(-[0-9]+)?"
claim_range_limit=100
# check_claimed_line <unit file> <topic> <claim> <path> <line>: the cited line is not added by the diff and is,
# unchanged, at the base ref.
check_claimed_line() {
  local unit_file=$1 unit_topic=$2 claim=$3 claimed_path=$4 claimed_line=$5 head_file_text head_line_count claimed_text
  if grep -qxF -- "$claimed_path:$claimed_line" "$work/added-lines.txt"; then
    problem "$unit_file: $unit_topic cites $claimed_path:$claimed_line as \"$claim\", but review.diff adds that line: a line the diff adds or moves is new code"
    return
  fi
  if [ -z "$base_ref" ]; then
    problem "$unit_file: $unit_topic cites $claimed_path:$claimed_line as \"$claim\", but meta.env names no BASE to check it against"
    return
  fi
  head_file_text=$(git -C "$repo_root" show "$head_sha:$claimed_path" 2>/dev/null || true)
  head_line_count=$(printf '%s' "$head_file_text" | awk 'END { print NR + 0 }')
  if [ "$claimed_line" -lt 1 ] || [ "$claimed_line" -gt "$head_line_count" ]; then
    problem "$unit_file: $unit_topic cites $claimed_path:$claimed_line as \"$claim\", but the file has no such line ($head_line_count lines), so there is nothing to compare with the base ref"
    return
  fi
  claimed_text=$(printf '%s\n' "$head_file_text" | sed -n "${claimed_line}p")
  if ! git -C "$repo_root" show "$base_ref:$claimed_path" 2>/dev/null | grep -qxF -- "$claimed_text"; then
    problem "$unit_file: $unit_topic cites $claimed_path:$claimed_line as \"$claim\", but that exact line is not in $claimed_path at the base ref: it is new code"
  fi
}
if [ -f "$work/awk.txt" ]; then
  while IFS=$'\t' read -r _ unit_file unit_topic unit_kind unit_verdict unit_text; do
    # (a) A location tagged "pre-existing: path:line" (or unchanged, matches main, and in a box moved) must be there,
    # unchanged, at the base. Only tagged locations are checked; a unit that says pre-existing with no tag fails.
    claim_words='pre-?existing|moved|unchanged|matches main'
    [ "$unit_kind" != finding ] || claim_words='pre-?existing|unchanged|matches main'
    is_claim_exempt=false
    [ "$unit_kind" = box ] && [ "$unit_verdict" = FAIL ] && is_claim_exempt=true
    claim_lists=""
    $is_claim_exempt || claim_lists=$(printf '%s\n' "$unit_text" | grep -Eio "($claim_words):[[:space:]]*$claim_location(,[[:space:]]*$claim_location)*" || true)
    # Each "pre-existing" (not preceded by not, no or non) is one claim and needs its own tag.
    pre_existing_claim_count=0 pre_existing_tag_count=0
    if ! $is_claim_exempt; then
      pre_existing_claim_count=$(printf '%s' "$unit_text" | tr '[:upper:]' '[:lower:]' | sed -E 's/(^|[^a-z])(not|no|non)[ -]+pre-?existing/\1/g' | { grep -Eo '(^|[^a-z])pre-?existing' || true; } | wc -l | tr -d ' ')
      pre_existing_tag_count=$(printf '%s\n' "$claim_lists" | grep -Eic '^pre-?existing:' || true)
    fi
    if [ "$pre_existing_claim_count" -gt "$pre_existing_tag_count" ]; then
      problem "$unit_file: $unit_topic says pre-existing $pre_existing_claim_count times but tags $pre_existing_tag_count: write \"pre-existing: path:line\" for each claim (a list \"pre-existing: a.sh:2, a.sh:9\" or a range \"a.sh:2-5\" is one claim), so every line is checked against the base"
    fi
    unit_locations=$(printf '%s\n' "$unit_text" | grep -Eo "$LOCATION_PATTERN" | sort -u || true)
    [ -n "$unit_locations" ] || continue
    # A FAIL box cites the lines it passes beside the one it fails; its finding names the failing line.
    if ! $is_claim_exempt; then
      while IFS= read -r unit_location; do
        printf '%s\t%s\t%s\t%s\n' "${unit_location/:L/:}" "$unit_topic" "$unit_verdict" "$unit_text" >> "$work/locations.txt"
      done <<< "$unit_locations"
    fi
    while IFS= read -r claim_list; do
      [ -n "$claim_list" ] || continue
      claim=${claim_list%%:*}
      while IFS= read -r claimed_location; do
        claimed_path=${claimed_location%%:*}
        claimed_range=${claimed_location#*:}
        claimed_range=${claimed_range//L/}
        first_line=${claimed_range%%-*}
        last_line=${claimed_range##*-}
        if [ "$last_line" -lt "$first_line" ] || [ $((last_line - first_line)) -ge "$claim_range_limit" ]; then
          problem "$unit_file: $unit_topic cites $claimed_location as \"$claim\", a range that is backwards or longer than $claim_range_limit lines: cite the lines themselves"
          continue
        fi
        for ((claimed_line = first_line; claimed_line <= last_line; claimed_line++)); do
          check_claimed_line "$unit_file" "$unit_topic" "$claim" "$claimed_path" "$claimed_line"
        done
      done <<< "$(printf '%s\n' "${claim_list#*:}" | grep -Eo "$claim_location")"
    done <<< "$claim_lists"
  done < <(grep '^U	' "$work/awk.txt" || true)
fi
# (b) One path:line passed in one topic block and failed (a finding) in another, unless the passing box
# says "see <that topic>" (alone or in a list: "see correctness, security and structure").
awk -F '\t' '
  { loc = $1; topic = $2; verdict = $3; text = tolower($4)
    if (verdict == "FAIL") { fail_topics[loc] = fail_topics[loc] " " topic; next }
    pass_topics[loc] = pass_topics[loc] " " topic; pass_text[loc, topic] = text
  }
  END {
    for (loc in fail_topics) {
      n = split(pass_topics[loc], passers, " ")
      for (i = 1; i <= n; i++) {
        m = split(fail_topics[loc], failers, " ")
        for (j = 1; j <= m; j++) {
          if (passers[i] == failers[j] || (loc SUBSEP passers[i] SUBSEP failers[j]) in reported) continue
          see_list_pattern = "see ([a-z-]+(, and |, | and ))*" tolower(failers[j]) "([^a-z-]|$)"
          if (pass_text[loc, passers[i]] ~ see_list_pattern) continue
          reported[loc, passers[i], failers[j]] = 1
          printf "verdicts/: %s is PASS in TOPIC: %s and FAIL in TOPIC: %s: a line is not both; settle it (fix the verdict, or write \"see %s\" in the passing box when they judge different things)\n", loc, passers[i], failers[j], failers[j]
        }
      }
    }
  }' "$work/locations.txt" | sort -u >> "$problems"

# The rules of the repo's own CLAUDE.md (bold-led bullets) each get a verdict in the project-conventions
# block: a box that names the rule's bold lead-in.
if grep -q '^G	project-conventions$' "$work/awk.txt" 2>/dev/null && git -C "$repo_root" cat-file -e "$head_sha:CLAUDE.md" 2>/dev/null; then
  git -C "$repo_root" show "$head_sha:CLAUDE.md" | grep -oE '^[[:space:]]*[-*] \*\*[^*]+\*\*' | sed -E 's/^[[:space:]]*[-*] \*\*//; s/\*\*$//; s/[:.[:space:]]+$//' | sort -u > "$work/claude-rules.txt" || true
  required_box_count=$((required_box_count + $(grep -c . "$work/claude-rules.txt" || true)))
  awk -F '\t' '$1 == "U" && $3 == "project-conventions" && $4 == "box" { print tolower($6) }' "$work/awk.txt" > "$work/conventions-boxes.txt"
  while IFS= read -r claude_rule; do
    [ -n "$claude_rule" ] || continue
    lowered_rule=$(printf '%s' "$claude_rule" | tr '[:upper:]' '[:lower:]')
    grep -qF -- "$lowered_rule" "$work/conventions-boxes.txt" \
      || problem "TOPIC: project-conventions has no verdict for the CLAUDE.md rule \"$claude_rule\": grade it in a box that names it (PASS or N/A saying what was checked and what was found, FAIL with path:line)"
  done < "$work/claude-rules.txt"
fi

# Citations resolve at the head. A path that is only a file's name is told where the file is.
citation_count=0
if [ "${#files[@]}" -gt 0 ]; then
  citation_count=$(grep -hEo '[A-Za-z0-9_./-]+:L?[0-9]+@[0-9a-fA-F]{4,40}' "${files[@]}" | sort -u | grep -c . || true)
  citation_out=$work/citations.txt
  if ! bash "$scripts_dir/check-topic-citations.sh" ${citation_tree_args[@]+"${citation_tree_args[@]}"} "$head_sha" "$repo_root" "${files[@]}" > "$citation_out" 2>"$work/citations.err"; then
    if [ -s "$citation_out" ]; then
      while IFS= read -r citation_line; do
        cited=$(printf '%s' "$citation_line" | sed -E 's/^[^:]*: ([^:]+):L?[0-9]+@.*$/\1/')
        hint=""
        case "$cited" in
          */*) ;;
          *) match=$(git -C "$repo_root" ls-tree -r --name-only "${round_tree:-$head_sha}" | awk -v base="$cited" '{ n = split($0, p, "/") } p[n] == base' | head -n 3 | paste -sd ' ' -)
             [ -z "$match" ] || hint=" (cite the repo path: $match)" ;;
        esac
        problem "$citation_line$hint"
      done < "$citation_out"
    else
      problem "check-topic-citations.sh failed: $(head -n 1 "$work/citations.err")"
    fi
  fi
fi

# Round 1 has a SCOPE: block marking each of §G1 to §G5 once, and a §G12 line.
if ! $is_later_round && ! $is_own_block; then
  if [ ! -f "$work/awk.txt" ] || ! grep -q '^K	scope$' "$work/awk.txt"; then
    problem "verdicts/: no SCOPE: block"
  else
    for scope_box in §G1 §G2 §G3 §G4 §G5; do
      scope_hits=$(awk -F '\t' -v id="$scope_box" '$1 == "B" && ($2 == id || index($2, id " ") == 1) { n++ } END { print n + 0 }' "$work/awk.txt")
      [ "$scope_hits" -eq 1 ] || problem "verdicts/: SCOPE: marks $scope_box $scope_hits time(s); one verdict per box"
    done
    # §G12: a sweep only finds what it searches for; a file read whole shows the rest (an unneeded
    # memo, a cast the type already allows, one element written twice). Its line names each changed file.
    # The line and its wrapped continuation lines, up to the next box or block.
    whole_read_line=$(cat "${files[@]}" | awk '/^- \[(PASS|FAIL)\] §G12:/ && !done { reading = 1; print; next } reading && (/^- / || /^[A-Z]+:/ || /^$/) { reading = 0; done = 1 } reading { print }' || true)
    if [ -z "$whole_read_line" ]; then
      problem "verdicts/: SCOPE: has no §G12 line: read each changed file whole at the head and name it with its line count"
    else
      while IFS= read -r changed_path; do
        [ -n "$changed_path" ] || continue
        grep -qF -- "$changed_path" <<<"$whole_read_line" || problem "verdicts/: SCOPE: §G12 does not name $changed_path: read it whole at the head and name it with its line count"
      done < "$round_dir/changed-files.txt"
    fi
  fi
fi

# One reviewer dispatch per topic: two verdict files stamped with the same REVIEWER: id came from one
# dispatch that graded several topics.
reviewer_ids=$work/reviewer-ids.txt
: > "$reviewer_ids"
for verdict_file in "${files[@]+"${files[@]}"}"; do
  # Topic blocks only: the scope block, the checklist and a judge's verification record are the session's.
  if ! grep -q '^TOPIC:' "$verdict_file" || grep -q '^TOPIC:[[:space:]]*verification' "$verdict_file"; then continue; fi
  reviewer_id=$(sed -n 's/^REVIEWER:[[:space:]]*//p' "$verdict_file" | head -n 1 | tr -d '[:space:]')
  [ -z "$reviewer_id" ] || printf '%s\t%s\n' "$reviewer_id" "$(basename "$verdict_file")" >> "$reviewer_ids"
done
sort "$reviewer_ids" | awk -F '\t' '
  { files[$1] = files[$1] (files[$1] == "" ? "" : ", ") $2; count[$1]++ }
  END { for (id in count) if (count[id] > 1) printf "verdicts/: %s carry the same REVIEWER: %s; dispatch one reviewer per topic\n", files[id], id }' | sort >> "$problems"

# A later round's receipt lines.
rename_count=0
if $is_later_round && ! $is_own_block; then
  receipt_text=""
  [ "${#files[@]}" -eq 0 ] || receipt_text=$(cat "${files[@]}")
  for receipt_line in "fixes re-checked" "rewrites checked" "rename-only lines kept"; do
    # A here-string, not printf into grep -q: grep -q stops at the first match and, under pipefail, a
    # large receipt makes printf fail on the closed pipe, so a line that is there reads as missing.
    grep -Eq "(^|[^0-9])[0-9]+ $receipt_line" <<<"$receipt_text" \
      || problem "verdicts/: no \"<n> $receipt_line\" line (write it in verdicts/checklist.txt, 0 when none)"
  done
  rename_count=$(bash "$scripts_dir/rename-only-lines.sh" "$round_dir/review.diff" | grep -c . || true)
  claimed=$(printf '%s\n' "$receipt_text" | sed -nE 's/.*(^|[^0-9])([0-9]+) rename-only lines kept.*/\2/p' | head -n 1)
  if [ -n "$claimed" ] && [ "$claimed" -ne "$rename_count" ]; then
    problem "verdicts/: \"$claimed rename-only lines kept\" but rename-only-lines.sh lists $rename_count for this round's diff"
  fi
fi

if [ -s "$problems" ]; then
  cat "$problems"
  exit 1
fi
# Every block is in and the checks pass: the round's edit lock (review-lock.sh) is lifted. A reviewer checking
# its own block (--own-block) lifts nothing.
if ! $is_own_block; then
  # The content check behind the lock: a guard reads a command's text, never what a script it starts writes, so
  # the repo's content is compared with what the round opened on. A change voids the round's result.
  locked_tree=$(sed -n 's/^tree=//p' "$round_dir/review.lock" 2>/dev/null | head -n 1 || true)
  if [ -n "$locked_tree" ]; then
    closing_tree=$(cd "$repo_root" && bash "$scripts_dir/tree-hash.sh" 2>/dev/null) || closing_tree=""
    changed_since_lock=""
    [ -z "$closing_tree" ] || changed_since_lock=$(cd "$repo_root" && bash "$scripts_dir/tree-changes.sh" "$locked_tree" "$closing_tree" 2>/dev/null | head -n 20 | paste -sd ' ' - || true)
    if [ -n "$changed_since_lock" ]; then
      rm -f "$round_dir/review.lock"
      echo "$script_name: this round's result is void: the repo changed while the reviewers graded it, in files no edit guard saw written: $changed_since_lock. The review graded other content. Tell the person how each file changed and why before going on, then start a new round (the plan's round count applies). Don't work around this. Any other route is caught."
      exit 1
    fi
  fi
  rm -f "$round_dir/review.lock"
fi

short_sha_length=7
short_head=${head_sha:0:short_sha_length}
{
  echo "TOPIC: verification"
  echo "STATUS: PASS"
  echo "BOXES:"
  echo "- [PASS] §V3: $block_count topic block(s), $box_count box(es): each STATUS matches its boxes, no box contradicts its verdict, $sweep_count sweep receipt(s) each followed by its per-hit path:line verdicts, a block for every topic select-topics.sh lists ($topics)${tests_ran_line:+; $tests_ran_line}"
  echo "- [PASS] §V13: every box of each topic's checklist has a verdict with evidence ($required_box_count checklist box(es))"
  echo "- [PASS] §V12: $citation_count citation(s) path:line@sha, every one resolves at head $short_head"
  if $is_own_block; then
    :
  elif $is_later_round; then
    echo "- [PASS] §V8: the round's \"fixes re-checked\" and \"rewrites checked\" lines are in verdicts/"
    echo "- [PASS] §V9: $rename_count rename-only lines kept, as rename-only-lines.sh lists for the round's diff"
  else
    echo "- [PASS] §V7: SCOPE: block marks §G1 to §G5 once each, each with evidence, and §G12 names every changed file read whole"
  fi
  echo "FINDINGS:"
  echo "- none"
  echo "SOURCE: verify-topic-blocks.sh (mechanical receipts only; whether each trigger group's receipt is there, §V4 cited library claims, §V5 renamed-is-not-fixed and §V6 defended findings are not judged by a script)"
}

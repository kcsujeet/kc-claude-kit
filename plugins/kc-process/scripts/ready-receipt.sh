#!/usr/bin/env bash
# Writes and checks the receipts of kc-process:ready-for-human-review: one file per commit
# handed over, named by its full SHA, under
# ${KC_READY_DIR:-$HOME/.claude/ready-for-human-review}. guard-hand-off.sh lets a
# PR go to review only when its head commit has one.
#
#   ready-receipt.sh write <sha> --rounds <1-3> --open <n> --pass <dir>
#                    [--size small|full] [--scope-approved "<the user's words>"]
#       After a pass: its topic rounds, the findings it left open for the
#       user, the pass folder, and the size pass-size.sh gave it. The receipt
#       records clean=yes only when the last round found nothing, <sha> is its
#       head and nothing is open; guard-merge.sh merges only a clean head.
#       Refused unless the pass folder shows the pass ran (see below) and
#       kc-process:self-correct left a record for <sha>'s content (self-correct-record.sh
#       check <tree of sha>): a commit's tree is the content, so a record made
#       before the commit, on the working tree, matches the commit. The receipt
#       names the tree (tree=), and is also kept under tree-<tree>: another commit
#       of the same content (an amend, a rebase, a squash) finds it, so check
#       answers for content, not only for the one SHA.
#   ready-receipt.sh write <sha> --after <pass-sha> [--body-changed]
#       After commits that only hold fixes to that pass: the ones the user
#       picked from its open list, or a reviewer asked for. It lets the PR
#       stay in review but never makes the head clean: to merge, review those
#       fixes as the pass's next round and write --rounds <k> for the new
#       head. A PR already with a human reviewer needs only two things for
#       the new content: a clean self-correct record for its tree (the fixes
#       were reviewed and fixed until clean), and a reply on every comment
#       (below). The hand-off checklist and the PR body are not graded
#       again: the pass's verdicts are copied. --body-changed says the PR
#       body or its scope changed since the pass: the write is then refused
#       unless --verdicts <graded checklist> grades the checklist again, and
#       nothing is copied. Refused unless <pass-sha> has a pass or --after receipt and
#       <sha> descends from it. Run it from the repo root. A <sha> that is a
#       merge of the default branch into a clean head, adding nothing the
#       default branch did not have (only a plugin manifest's version field or
#       CHANGELOG entry order resolved), is clean with no new pass: the write
#       says so, and check --clean accepts it (guard-merge.sh merges it).
#   ready-receipt.sh write <sha> --checklist [--ledger <dir>]
#       After walking the repo's hand-off checklist alone, before opening a
#       draft PR in a repo whose checklist applies to drafts. A checklist whose
#       front matter holds `ledger: true` (a repo whose PRs carry lessons)
#       also needs --ledger: a folder with feedback.tsv (feedback-ledger.sh
#       list's output) and ledger.tsv (a verdict per item), which must pass
#       feedback-ledger.sh check against this PR's diff from the default
#       branch, plus any *.diff in the folder (a lesson PR in another repo).
#       A `covered` verdict is checked against the rules as they were at the
#       merge-base, plus each folder inside the ledger folder (another repo's
#       rules as they were). --ledger without --checklist is a usage error.
#       Each lesson also needs the record fields feedback-ledger.sh describes
#       (class, examples, mechanism, why-not-higher, proof). Front matter
#       with `public: true` (a public repo) makes this PR's own diff a
#       --public-diff, so it must name no client term of the terms file.
#   ready-receipt.sh write <sha> --verdicts <graded-checklist> [--task <KEY>]
#       Records the checklist verdicts of the repo's hand-off checklist as it
#       is at <sha> (.claude/hand-off-checklist.md), beside the receipt, in
#       <sha>.checklist. The graded file is the checklist with each box's
#       `[ ]` replaced by `[PASS]`, `[FAIL]` or `[N/A: reason]` (the box's
#       text copied as it is, or its first 20+ characters). A box with no
#       line, FAIL, or N/A with no reason is recorded as unmet. It can be
#       given with any other write mode, or alone; --task <KEY> (a tracker
#       issue key) lets guard-tracker-transition.sh find it with no repo.
#       A `--after` write copies the pass's verdicts when the checklist is
#       unchanged.
#   ready-receipt.sh check <sha> --checklist [--repo <dir>]
#       Exits 0 when the repo at <dir> has no hand-off checklist at <sha>, or
#       every box has PASS or N/A with a reason; otherwise prints one line per
#       unmet box (its first 80 characters) and exits 1.
#   ready-receipt.sh check-task <KEY>
#       The same for the newest verdicts recorded with --task <KEY>.
#   ready-receipt.sh check <sha> [--pass | --clean]
#       Exits 0 and prints the receipt when there is one, 1 otherwise. With
#       --pass, a receipt for the checklist alone doesn't count: handing a PR
#       to review needs the pass. With --clean, only a pass whose last round
#       found nothing counts (clean=yes): what guard-merge.sh needs. A merge of
#       the default branch into a clean head that adds nothing of its own counts.
#   ready-receipt.sh write <sha> --preflight --rounds <1-3> --open <n> --pass <dir>
#       The same checks of the pass folder's records, shape only and fast: it
#       reads the saved review.diff and changed-files.txt of each round instead
#       of making them again from git, asks the PR host nothing and skips the
#       risk check of the fixes. It writes no receipt and prints every missing
#       or malformed item; run it after saving the records, before the real
#       write. A real write also lists every problem at once, not the first.
#   ready-receipt.sh help
#       Prints this text and the exact line formats of the pass folder's files.
#
# The pass folder holds round-1/, gather-review.sh's --out-dir for the one
# topic round (review.diff, changed-files.txt, meta.env) plus a verdicts/
# folder with the blocks its agents returned, copied verbatim, and the
# orchestrator's SCOPE: block. The review's diff is made again from git,
# BASE...HEAD_SHA as meta.env names them, so the topics it needs come from the
# real change, not from a saved file. When <sha> is past round 1's head, or a
# finding is left open, the folder also holds fixes.txt, one tab-separated line per round-1 finding:
#
#   fixed<TAB><finding><TAB><test file>   a fix, and the test that fails when
#                                         it is broken
#   mechanical<TAB><finding>              a fix that changes no behaviour (a
#                                         rename, deletion, move or comment),
#                                         held by lint and types
#   open<TAB><finding><TAB><why>          left for the user: fails safe, needs
#                                         a decision, or pre-existing
#
# Rounds converge or stop. Round 1 reviews the whole change. Each later round,
# round-<k>/ in the pass folder, reviews only the fixes since round <k-1>'s head
# (gather-review.sh --branch <that head>): lines an earlier round passed are not
# read again. Each later round also holds uses.txt (trace-uses.sh on its diff:
# what the fixes changed and every use of it in code no diff touched) and
# uses-verdicts.txt, one line per listed use, `<use line><TAB>fine|breaks|changes<TAB><reason>`:
# the why (three or more words) says what was read, so a verdict stamped on every line unread shows.
# Each round's fixes must be smaller (changed lines) than the round before's.
# Past round 3 the fixes keep making findings: --rounds 4 is refused, and the
# approach goes back to the user.
#
# A write after a pass is refused unless:
#   - the round has a well-formed block (TOPIC:, STATUS:, BOXES: with evidence
#     on every box) for every topic select-topics.sh lists for its diff (the
#     project-conventions topic only when .claude/review-conventions.md was in
#     the repo at that review's head: a pass can add the file midway), and for
#     verification, and a SCOPE: block marking §G1-§G5 and §G12 each once,
#     PASS, FAIL or N/A, with evidence;
#   - <sha> descends from round 1's head;
#   - when there are fix commits (round 1's head to <sha>), fixes.txt has a
#     well-formed line per finding, each `fixed` line names a test file those
#     commits added or changed, and its `open` lines number --open;
#   - when the fix commits touch a file outside round
#     1's diff that is not a test, or bring a risk pass-size.sh reports that round 1's diff did
#     not have (a new kind: payments, data deletion), --scope-approved carries
#     the user's words approving that.
# A write of a pass or an --after receipt is also refused while the PR has a comment its author has
# not answered (unanswered-pr-comments.sh: inline and top-level; top-level comments from bot accounts are skipped); with no
# PR or no network that check prints a note and passes.
# It checks presence and shape, not whether the verdicts are true. Run it from
# the repo root; the commits must be in the local clone.
set -euo pipefail

preflight=false
receipts_dir=${KC_READY_DIR:-$HOME/.claude/ready-for-human-review}
scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer || echo /nonexistent)/scripts
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

# The exact line formats of the pass folder's files; a TAB is a literal tab character.
print_formats() {
  cat <<'FORMATS'

Pass folder, and the exact lines each file must hold:
  round-<k>/verdicts/<name>.txt   one topic's block, as it returned:
                                    TOPIC: <name>
                                    STATUS: PASS | PASS (N/A) | FAIL
                                    BOXES:
                                    - [PASS|FAIL|N/A] <box id>: <evidence>
                                    FINDINGS:
                                  and, in round 1, one block  SCOPE:  BOXES:  with
                                  - [PASS|FAIL|N/A] §G1: <evidence>  through §G5, each once.
                                  Verification: an agent's block, or the output of
                                  verify-topic-blocks.sh (it carries SOURCE: verify-topic-blocks.sh
                                  and is run again here, so it must still pass).
  fixes.txt                       one line per round-1 finding, fields split by TAB:
                                    fixed<TAB><finding><TAB><test file the fix commits changed>
                                    mechanical<TAB><finding>
                                    open<TAB><finding><TAB><reason>
                                  <reason> is exactly one of: fails safe | needs a decision |
                                  pre-existing  (those words and nothing after them).
  round-<k>/uses.txt              trace-uses.sh's output; each use is a line starting with two
                                  spaces:  "  <path>:<line>: <text>"
  round-<k>/uses-verdicts.txt     one line per use line:  <the use line copied exactly, its two
                                  leading spaces included><TAB>fine|breaks|changes<TAB><reason, three
                                  or more words: what was read and found>
  final.txt                       after round 3 found something, one line per finding:
                                    fixed<TAB><finding><TAB><test file the final fixes changed>
                                    dismissed<TAB><finding><TAB><reason>
                                    asked<TAB><finding><TAB><the user's words>
FORMATS
}

usage() {
  awk '/^#   ready-receipt.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0" >&2
  print_formats >&2
  exit 2
}

is_full_sha() {
  printf '%s' "$1" | grep -Eqx '[0-9a-f]{40}'
}

problems=()
dismissals=()
record_problem() { problems+=("$1"); }

# Prints a review folder's verdict files, each ended by a newline: a file saved
# without one would join its last line to the next file's TOPIC: line and hide
# that block.
print_verdicts() {
  local file
  for file in "$pass_dir/$1"/verdicts/*; do
    cat "$file"
    echo
  done
}

# Prints one line per block in the verdict text on stdin:
#   block<TAB><TOPIC name|SCOPE><TAB><status><TAB><boxes with evidence><TAB><malformed boxes><TAB><their labels>
# and one line per SCOPE box: scope<TAB><id><TAB><verdict><TAB><evidence>.
# Code fences around a pasted block are ignored. What a topic box needs is a
# verdict, an id and evidence, in whatever layout the topic gave them: a box
# with nothing after its id (its colon missing too) counts when evidence
# follows under it as indented lines or a table, blank lines between or not;
# another box or a block header (STATUS:, FINDINGS:) under it is not evidence.
summarize_blocks() {
  awk '
    function trim(s) { sub(/^[[:space:]]+/, "", s); sub(/[[:space:]]+$/, "", s); return s }
    function strip_label(s) { sub(/^[A-Z]+:/, "", s); return trim(s) }
    # A topic that graded two diffs headed its blocks `TOPIC: <name> (<label>)`; the
    # one trailing parenthesised label is dropped, so the topic name is <name>.
    function get_topic_name(s) { s = strip_label(s); sub(/[[:space:]]*\([^()]*\)$/, "", s); return s }
    function mark_malformed(box_label) { malformed++; malformed_labels = malformed_labels (malformed_labels == "" ? "" : ", ") box_label }
    function get_box_label(s) { s = trim(s); sub(/[[:space:]].*$/, "", s); sub(/:$/, "", s); return s == "" ? "a box with no id" : s }
    function is_nested_text(line) { return line ~ /^[[:space:]]+[^[:space:]]/ || line ~ /^\|/ }
    function is_box_line(line) { return line ~ /^[[:space:]]*- \[(PASS|FAIL|N\/A)\]/ }
    function is_block_header(line) { return line ~ /^[[:space:]]*(TOPIC|SCOPE|STATUS|BOXES|FINDINGS):/ }
    function is_evidence_line(line) { return is_nested_text(line) && !is_box_line(line) }
    function settle_bare_box(has_nested_evidence) {
      if (!awaiting_evidence) return
      if (has_nested_evidence) boxes++
      else mark_malformed(pending_label)
      awaiting_evidence = 0
    }
    function emit_block() {
      settle_bare_box(0)
      if (kind != "") printf "block\t%s\t%s\t%d\t%d\t%s\n", name, (status == "" ? "-" : status), boxes, malformed, malformed_labels
      kind = ""
    }
    /^[[:space:]]*```/ { next }
    /^TOPIC:/ { emit_block(); kind = "topic"; name = get_topic_name($0); status = ""; boxes = 0; malformed = 0; malformed_labels = ""; section = ""; next }
    /^SCOPE:/ { emit_block(); kind = "scope"; name = "SCOPE"; status = "-"; boxes = 0; malformed = 0; malformed_labels = ""; section = "boxes"; next }
    kind == "" { next }
    /^STATUS:/ { settle_bare_box(0); status = strip_label($0); next }
    /^BOXES:/ { settle_bare_box(0); section = "boxes"; next }
    /^FINDINGS:/ { settle_bare_box(0); section = "findings"; next }
    awaiting_evidence && is_block_header($0) { settle_bare_box(0) }
    awaiting_evidence && is_evidence_line($0) { settle_bare_box(1); next }
    section == "boxes" && /^[[:space:]]*- \[/ {
      settle_bare_box(0)
      line = $0
      sub(/^[[:space:]]*- \[/, "", line)
      verdict = substr(line, 1, index(line, "]") - 1)
      rest = substr(line, index(line, "]") + 1)
      colon = index(rest, ":")
      id = ""
      evidence = ""
      if (colon) {
        id = trim(substr(rest, 1, colon - 1))
        evidence = trim(substr(rest, colon + 1))
      } else {
        id = trim(rest)
      }
      is_known_verdict = verdict == "PASS" || verdict == "FAIL" || verdict == "N/A"
      has_id = id != ""
      has_evidence = evidence != ""
      if (is_known_verdict && has_id && has_evidence) {
        boxes++
        if (kind == "scope") printf "scope\t%s\t%s\t%s\n", id, verdict, evidence
      } else if (is_known_verdict && has_id && kind == "topic") {
        awaiting_evidence = 1
        pending_label = get_box_label(rest)
      } else {
        mark_malformed(get_box_label(rest))
      }
    }
    END { emit_block() }'
}

# Prints the summary's SCOPE rows for <box-id>, the id alone or followed by a
# title (`§G1 Stacking`), never an id with more digits after it.
get_scope_rows() {
  awk -F '\t' -v id="$2" '
    function is_box(field) { return field == id || index(field, id " ") == 1 }
    $1 == "scope" && is_box($2)' <<< "$1"
}

check_topic_block() {
  local review=$1 summary=$2 topic=$3 rows block_count status boxes malformed_box_count malformed_box_labels
  rows=$(printf '%s\n' "$summary" | awk -F '\t' -v topic="$topic" '$1 == "block" && $2 == topic')
  block_count=$(printf '%s' "$rows" | grep -c . || true)
  if [ "$block_count" -eq 0 ]; then
    record_problem "$review: no TOPIC: $topic block"
    return
  fi
  if [ "$block_count" -gt 1 ]; then
    record_problem "$review: $block_count TOPIC: $topic blocks; keep the one the topic returned last"
    return
  fi
  IFS=$'\t' read -r _ _ status boxes malformed_box_count malformed_box_labels <<< "$rows"
  case "$status" in
    PASS | 'PASS (N/A)' | FAIL) ;;
    *) record_problem "$review: TOPIC: $topic has no STATUS: PASS, PASS (N/A) or FAIL" ;;
  esac
  [ "$boxes" -gt 0 ] || record_problem "$review: TOPIC: $topic has no BOXES: line with a box"
  [ "$malformed_box_count" -eq 0 ] || record_problem "$review: TOPIC: $topic has $malformed_box_count box(es) with no verdict or no evidence: $malformed_box_labels"
}

check_scope_block() {
  local review=$1 summary=$2 box_id box_count malformed_box_count malformed_box_labels
  if ! printf '%s\n' "$summary" | grep -q $'^block\tSCOPE\t'; then
    record_problem "$review: no SCOPE: block"
    return
  fi
  IFS=$'\t' read -r _ _ _ _ malformed_box_count malformed_box_labels <<< "$(printf '%s\n' "$summary" | grep $'^block\tSCOPE\t' | head -n 1)"
  [ "$malformed_box_count" -eq 0 ] || record_problem "$review: SCOPE: has $malformed_box_count box(es) with no verdict or no evidence: $malformed_box_labels"
  for box_id in §G1 §G2 §G3 §G4 §G5 §G12; do
    box_count=$(get_scope_rows "$summary" "$box_id" | grep -c . || true)
    if [ "$box_count" -eq 0 ]; then
      record_problem "$review: SCOPE: has no $box_id box"
    elif [ "$box_count" -gt 1 ]; then
      record_problem "$review: SCOPE: marks $box_id $box_count times; one verdict per box"
    fi
  done
}

get_review_head() {
  sed -nE "s/^HEAD_SHA='?([0-9a-f]{40})'?$/\1/p" "$pass_dir/$1/meta.env" | head -n 1
}

# Prints a meta.env value of a review ($1 the review, $2 the key), or nothing.
get_review_meta() {
  sed -nE "s/^$2='?([^']*)'?$/\1/p" "$pass_dir/$1/meta.env" | head -n 1
}

# Prints what a review read, as something git diff accepts: the TREE a working-tree gather read, else
# its HEAD_SHA.
get_review_ref() {
  local tree
  tree=$(get_review_meta "$1" TREE)
  if [ -n "$tree" ]; then printf '%s\n' "$tree"; else get_review_head "$1"; fi
}

# Succeeds when $1 (a commit or a tree) is the content of $sha.
is_content_of_sha() {
  [ "$1" = "$sha" ] || [ "$1" = "$(git -C "$repo_root" rev-parse -q --verify "$sha^{tree}" 2>/dev/null)" ]
}

# Prints the commit a review's BASE names: origin's copy of a branch first, as
# gather-review.sh's PR mode names a bare branch the clone may hold stale.
get_review_base_commit() {
  local base
  base=$(sed -nE "s/^BASE='?([^']*)'?$/\1/p" "$pass_dir/$1/meta.env" | head -n 1)
  [ -n "$base" ] || return 0
  git -C "$repo_root" rev-parse -q --verify "origin/$base^{commit}" 2>/dev/null \
    || git -C "$repo_root" rev-parse -q --verify "$base^{commit}" 2>/dev/null \
    || true
}

# The round needs every topic its diff lists, verification and a SCOPE: block. The project-conventions topic is needed only when the repo had
# .claude/review-conventions.md at the review's head.
check_review() {
  local review=$1 with_scope=${2:-scope} dir=$pass_dir/$1 review_mode summary topic_report topics topic required head base_commit select_args=() verification_file is_worktree=false
  review_usable=false
  if [ ! -d "$dir" ]; then
    record_problem "$review: no $review/ folder in the pass folder"
    return
  fi
  for required in review.diff changed-files.txt meta.env; do
    [ -f "$dir/$required" ] || { record_problem "$review: no $required (save gather-review.sh's --out-dir there)"; return; }
  done
  if [ -z "$(ls -A "$dir/verdicts" 2>/dev/null)" ]; then
    record_problem "$review: no verdict blocks in $review/verdicts/"
    return
  fi
  head=$(get_review_head "$review")
  if ! git -C "$repo_root" cat-file -e "$head^{commit}" 2>/dev/null; then
    record_problem "$review: meta.env names no HEAD_SHA this clone has"
    return
  fi
  [ "$(get_review_meta "$review" MODE)" != worktree ] || is_worktree=true
  base_commit=$(get_review_base_commit "$review")
  if [ -z "$base_commit" ] && ! $is_worktree; then
    record_problem "$review: meta.env names no BASE this clone has"
    return
  fi
  # A working-tree gather read content no commit holds yet, so its saved diff is the record.
  if $preflight || $is_worktree; then
    cp "$dir/review.diff" "$regenerated_dir/$review.diff"
    cp "$dir/changed-files.txt" "$regenerated_dir/$review.files"
  else
    git -C "$repo_root" diff --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$base_commit...$head" > "$regenerated_dir/$review.diff"
    git -C "$repo_root" diff --no-ext-diff --name-only "$base_commit...$head" > "$regenerated_dir/$review.files"
  fi
  review_mode=$(get_review_meta "$review" REVIEW_MODE)
  case "${review_mode:-parallel}" in
    parallel | sequential) ;;
    *) record_problem "$review: meta.env REVIEW_MODE=$review_mode is neither parallel nor sequential (review-mode.sh prints the mode)"; return ;;
  esac
  review_usable=true
  summary=$(print_verdicts "$review" | summarize_blocks)
  # A later round reviews only the fixes, so its always-run topics follow what the delta touches.
  [ "$with_scope" = scope ] || select_args=(--later-round)
  topic_report=$(bash "$reviewer_scripts/select-topics.sh" "${select_args[@]+"${select_args[@]}"}" "$regenerated_dir/$review.diff" "$regenerated_dir/$review.files" "$repo_root")
  topics=$(printf '%s\n' "$topic_report" | sed -n 's/^TOPICS=//p')
  if ! git -C "$repo_root" cat-file -e "$head:.claude/review-conventions.md" 2>/dev/null; then
    topics=${topics/,project-conventions/}
  fi
  for topic in ${topics//,/ }; do
    check_topic_block "$review" "$summary" "$topic"
  done
  check_topic_block "$review" "$summary" verification
  [ "$with_scope" != scope ] || check_scope_block "$review" "$summary"
  # A verification block made by verify-topic-blocks.sh is only as good as its last run: run it again.
  verification_file=$(grep -l '^SOURCE: verify-topic-blocks.sh' "$dir"/verdicts/* 2>/dev/null | head -n 1 || true)
  if [ -n "$verification_file" ]; then
    local rerun_args=() rerun_output
    [ "$with_scope" = scope ] || rerun_args=(--later-round)
    if ! rerun_output=$(bash "$reviewer_scripts/verify-topic-blocks.sh" "${rerun_args[@]+"${rerun_args[@]}"}" "$dir" "$repo_root" 2>&1); then
      record_problem "$review: the verification block is verify-topic-blocks.sh's, and the script now finds:"
      while IFS= read -r line; do record_problem "  $line"; done <<< "$rerun_output"
    fi
  fi
}

readonly MAX_ROUNDS=3
# A use verdict's reason is at least this many words: "fine" alone says the use was not read.
readonly MIN_USE_REASON_WORDS=3
# With this many verdicts or more, one reason shared by all of them was stamped, not written per use.
readonly MIN_VERDICTS_FOR_STAMPED_REASON=3

# Prints the number of lines a unified diff adds or removes: every + or - line
# inside a hunk, whatever it starts with (a markdown bullet, a --flag); the
# ---/+++ file headers come before a file's first hunk and are not counted.
count_changed_lines() {
  awk '
    /^diff --git / { in_hunk = 0; next }
    /^@@ / { in_hunk = 1; next }
    { is_change = substr($0, 1, 1) == "+" || substr($0, 1, 1) == "-" }
    in_hunk && is_change { changed++ }
    END { print changed + 0 }' "$1"
}

# Prints the number of FAIL blocks among a review's verdicts.
count_failing_blocks() {
  print_verdicts "$1" | summarize_blocks | awk -F '\t' '{ is_block = $1 == "block"; is_failing = $3 == "FAIL" } is_block && is_failing { failing++ } END { print failing + 0 }'
}

# A later round's record of the uses of what its fixes changed: every use line
# in uses.txt (indented, as trace-uses.sh prints them) has one verdict line.
# A use marked breaks is a finding: count_broken_uses keeps such a round from
# being clean.
check_uses_record() {
  local review=$1 dir=$pass_dir/$1 has_uses_list=false has_uses_verdicts=false summary use_count missing bad sample_line
  [ -f "$dir/uses.txt" ] && has_uses_list=true
  [ -f "$dir/uses-verdicts.txt" ] && has_uses_verdicts=true
  if ! $has_uses_list || ! $has_uses_verdicts; then
    record_problem "$review: no uses.txt and uses-verdicts.txt (trace-uses.sh on the round's diff, and a verdict per use)"
    return
  fi
  # One pass over both files: the verdicts become a set keyed by the use line (read from the file,
  # so a backslash stays one), then each listed use is looked up in it.
  summary=$({ grep -E '^  [^ ]' "$dir/uses.txt" || true; } | awk -F '\t' -v min_reason_words="$MIN_USE_REASON_WORDS" -v min_stamped_verdicts="$MIN_VERDICTS_FOR_STAMPED_REASON" '
    FILENAME == ARGV[1] {
      is_verdict = $2 == "fine" || $2 == "breaks" || $2 == "changes"
      has_enough_reason_words = split($3, reason_words, " ") >= min_reason_words
      if (is_verdict && has_enough_reason_words) {
        judged[$1] = 1
        verdicts++
        if (!($3 in seen_reason)) { seen_reason[$3] = 1; distinct_reasons++ }
      }
      else if (length($0) > 0) { bad++; if (bad <= 2) bad_sample[bad] = $0 }
      next
    }
    { uses++; if (!($0 in judged)) { missing++; if (missing <= 2) missing_sample[missing] = $0 } }
    END {
      has_one_stamped_reason = (verdicts >= min_stamped_verdicts && distinct_reasons == 1)
      printf "count\t%d\t%d\t%d\t%d\n", uses, missing, bad, has_one_stamped_reason
      for (i = 1; i <= 2; i++) if (i in missing_sample) printf "missing\t%s\n", missing_sample[i]
      for (i = 1; i <= 2; i++) if (i in bad_sample) printf "bad\t%s\n", bad_sample[i]
    }' "$dir/uses-verdicts.txt" -)
  IFS=$'\t' read -r _ use_count missing bad has_one_stamped_reason <<< "$(printf '%s\n' "$summary" | sed -n 1p)"
  if [ "$missing" -gt 0 ]; then
    record_problem "$review: $missing of $use_count listed use(s) have no fine, breaks or changes line in uses-verdicts.txt (a line is the use line copied exactly from uses.txt, its two leading spaces included, a TAB, fine, breaks or changes, a TAB, then why in three or more words)"
    while IFS=$'\t' read -r _ sample_line; do record_problem "  no verdict for: $sample_line"; done < <(printf '%s\n' "$summary" | grep $'^missing\t' || true)
  fi
  if [ "$bad" -gt 0 ]; then
    record_problem "$review: $bad line(s) of uses-verdicts.txt are not <use line><TAB>fine|breaks|changes<TAB><reason, three or more words>: a verdict with no reason was not read"
    while IFS=$'\t' read -r _ sample_line; do record_problem "  malformed: $sample_line"; done < <(printf '%s\n' "$summary" | grep $'^bad\t' || true)
  fi
  # The same reason pasted on every use says none was read on its own.
  [ "$has_one_stamped_reason" = 0 ] || record_problem "$review: every line of uses-verdicts.txt gives the same reason: say what each use does with the change"
}

# Prints the number of findings a round's topic blocks list (bullets under FINDINGS:).
count_round_findings() {
  print_verdicts "$1" | awk '/^FINDINGS:/ { in_findings = 1; next } /^TOPIC:/ { in_findings = 0 } in_findings && /^- / && !/^- (none|None)/ { found++ } END { print found + 0 }'
}

# After the last allowed round still found something, the orchestrator settles
# each finding in final.txt, one tab-separated line each:
#   fixed<TAB><finding><TAB><test file>      a fix held by a test that fails without it
#   dismissed<TAB><finding><TAB><reason>     not worth fixing, and why (shown to the user)
#   asked<TAB><finding><TAB><user's words>   a product or design call the user made
# The fixes (last round's head to <sha>) must change fewer lines than the last
# round did. Prints each dismissal for the report. Records problems otherwise.
check_final_settlement() {
  local record=$pass_dir/final.txt finding_count=$1 last_round_size=$2 line_count=0 status finding detail fix_files fix_size
  if [ ! -f "$record" ]; then
    record_problem "round $MAX_ROUNDS still found $finding_count finding(s): settle each in final.txt (fixed, dismissed or asked), or ask the user about the approach"
    return
  fi
  fix_files=$(git -C "$repo_root" -c core.quotePath=false diff --name-only "$last_ref" "$sha")
  while IFS=$'\t' read -r status finding detail || [ -n "$status" ]; do
    [ -n "$status" ] || continue
    line_count=$((line_count + 1))
    if [ -z "$finding" ] || [ -z "$detail" ]; then
      record_problem "final.txt line $line_count: needs a finding and its test, reason or the user's words"
      continue
    fi
    case "$status" in
      fixed) printf '%s\n' "$fix_files" | grep -qxF "$detail" || record_problem "final.txt line $line_count: the final fixes don't add or change $detail" ;;
      dismissed) dismissals+=("$finding: $detail") ;;
      asked) ;;
      *) record_problem "final.txt line $line_count: '$status' is not fixed, dismissed or asked" ;;
    esac
  done < "$record"
  [ "$line_count" -ge "$finding_count" ] || record_problem "final.txt settles $line_count finding(s); round $MAX_ROUNDS found $finding_count"
  git -C "$repo_root" diff --no-color --no-ext-diff "$last_ref" "$sha" > "$regenerated_dir/final.diff"
  fix_size=$(count_changed_lines "$regenerated_dir/final.diff")
  [ "$fix_size" -lt "$last_round_size" ] || record_problem "the final fixes change $fix_size lines, round $MAX_ROUNDS changed $last_round_size: too big to land without a topic round; ask the user about the approach"
}

# Prints the number of uses a round's uses-verdicts.txt marks breaks.
count_broken_uses() {
  awk -F '\t' '$2 == "breaks" { broken++ } END { print broken + 0 }' "$pass_dir/$1/uses-verdicts.txt" 2>/dev/null || echo 0
}

# Checks rounds 2..<rounds>, starting from round 1's head ($2): each reviews only
# the fixes since the round before, records a verdict per use, and is smaller
# than the round before. Sets
# last_head to the last round's head. Not run in a subshell: its problems must
# reach the caller's list.
check_fix_rounds() {
  local rounds=$1 previous_head=$2 previous_ref=$3 round head base_commit size previous_size="" has_previous_round did_not_shrink is_worktree since_tree
  for ((round = 2; round <= rounds; round++)); do
    check_review "round-$round" no-scope
    # A round whose folder can't be read has no head to chain the next round from: it and the
    # checks that need the chain are skipped, and its own problems are already listed.
    if ! $review_usable; then
      previous_head=""
      previous_ref=""
      previous_size=""
      continue
    fi
    head=$(get_review_head "round-$round")
    base_commit=$(get_review_base_commit "round-$round")
    is_worktree=false
    [ "$(get_review_meta "round-$round" MODE)" != worktree ] || is_worktree=true
    if $is_worktree; then
      since_tree=$(get_review_meta "round-$round" SINCE_TREE)
      [ -z "$previous_ref" ] || [ "$since_tree" = "$previous_ref" ] \
        || record_problem "round-$round: reviews from tree '$since_tree', not round $((round - 1))'s content $previous_ref: gather it with --worktree --since-tree $previous_ref"
    elif [ -n "$previous_head" ]; then
      [ "$base_commit" = "$previous_head" ] \
        || record_problem "round-$round: reviews from $base_commit, not round $((round - 1))'s head $previous_head: gather it with --branch $previous_head"
      git -C "$repo_root" merge-base --is-ancestor "$previous_head" "$head" 2>/dev/null \
        || record_problem "round-$round: its head does not descend from round $((round - 1))'s head"
    fi
    check_uses_record "round-$round"
    size=$(count_changed_lines "$regenerated_dir/round-$round.diff")
    has_previous_round=false; did_not_shrink=false
    [ -n "$previous_size" ] && has_previous_round=true
    $has_previous_round && [ "$size" -ge "$previous_size" ] && did_not_shrink=true
    if $did_not_shrink; then
      record_problem "round-$round: its fixes change $size lines, round $((round - 1))'s changed $previous_size: fixes that don't shrink are going in circles; stop and ask the user about the approach"
    fi
    previous_size=$size
    previous_head=$head
    previous_ref=$(get_review_ref "round-$round")
  done
  last_head=$previous_head
  last_ref=$previous_ref
}

# Paths of test files, as the conventions' sweeps read them.
readonly TEST_PATHS='(\.(test|spec)\.[A-Za-z0-9]+$|_(test|spec)\.[A-Za-z0-9]+$|(^|/)test_[^/]*\.py$|(^|/)(test|tests|spec|__tests__|__mocks__|e2e)/)'

# Checks fixes.txt, the record of what became of each round-1 finding, against
# the fix commits (round 1's head to <sha>) and --open.
check_fixes_record() {
  local round_one_ref=$1 open=$2 record=$pass_dir/fixes.txt fix_files line_number=0 open_lines=0 status finding detail
  if [ ! -f "$record" ]; then
    record_problem "no fixes.txt in the pass folder: the commits since round 1 hold fixes, and each needs its line (fixed, mechanical or open)"
    return
  fi
  fix_files=$(git -C "$repo_root" -c core.quotePath=false diff --name-only "$round_one_ref" "$sha")
  while IFS=$'\t' read -r status finding detail || [ -n "$status" ]; do
    line_number=$((line_number + 1))
    [ -n "$status" ] || continue
    if [ -z "$finding" ]; then
      record_problem "fixes.txt line $line_number: no finding after '$status'"
      continue
    fi
    case "$status" in
      fixed)
        if [ -z "$detail" ]; then
          record_problem "fixes.txt line $line_number: a fix names the test that fails when it is broken"
        elif ! printf '%s\n' "$detail" | grep -Eq "$TEST_PATHS"; then
          record_problem "fixes.txt line $line_number: $detail is not a test file"
        elif ! printf '%s\n' "$fix_files" | grep -qxF "$detail"; then
          record_problem "fixes.txt line $line_number: the fix commits don't add or change $detail"
        fi ;;
      mechanical | writer) ;;
      open)
        open_lines=$((open_lines + 1))
        case "$detail" in
          'fails safe' | 'needs a decision' | 'pre-existing') ;;
          *) record_problem "fixes.txt line $line_number: an open finding's reason is exactly one of: fails safe | needs a decision | pre-existing (the third field, nothing after those words); got '$detail'" ;;
        esac ;;
      *) record_problem "fixes.txt line $line_number: '$status' is not fixed, mechanical or open" ;;
    esac
  done < "$record"
  [ "$open_lines" = "$open" ] || record_problem "fixes.txt has $open_lines open line(s), --open says $open"
}

# Prints the kinds of risk pass-size.sh reports for <diff> and <changed-files>,
# one per line, without the path it names (`payments`, not
# `payments (shop/pay.sh)`); `pass-size.sh failed` when it can't run, so the
# user is asked rather than the check skipped.
list_risk_kinds() {
  local report
  # Its stderr (GNU awk's warnings among it) is no part of the receipt's output;
  # a failure still counts as a risk.
  report=$(bash "$reviewer_scripts/pass-size.sh" "$1" "$2" "$repo_root" 2>/dev/null) || report="risk: pass-size.sh failed"
  printf '%s\n' "$report" | sed -n 's/^risk: //p' | grep -vx none | sed -E 's/ \(.*\)$//' | sort -u
}

# Prints what the fix commits (round 1's head to <sha>) add to round 1's
# footprint: files outside its diff that are not tests (a fix brings its test),
# and kinds of risk its diff didn't have.
# A fix inside an auth or payments change asks nothing new. Paths are quoted as
# gather-review.sh quotes round 1's list.
get_widened_footprint() {
  local round_one_ref=$1 round_one_files=$regenerated_dir/round-1.files fix_diff fix_files outside round_one_risks fix_risks new_risks
  fix_diff=$(mktemp)
  fix_files=$(mktemp)
  git -C "$repo_root" diff --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ "$round_one_ref" "$sha" > "$fix_diff"
  git -C "$repo_root" diff --name-only "$round_one_ref" "$sha" > "$fix_files"
  outside=$(grep -vxF -f "$round_one_files" "$fix_files" | grep -vE "$TEST_PATHS")
  round_one_risks=$(list_risk_kinds "$regenerated_dir/round-1.diff" "$round_one_files")
  fix_risks=$(list_risk_kinds "$fix_diff" "$fix_files")
  new_risks=$(comm -13 <(printf '%s\n' "$round_one_risks") <(printf '%s\n' "$fix_risks"))
  rm -f "$fix_diff" "$fix_files"
  [ -z "$outside" ] || printf 'outside round 1: %s\n' "$outside"
  [ -z "$new_risks" ] || printf 'new risk: %s\n' "$new_risks"
}

write_pass_receipt() {
  local rounds=$1 open=$2 size=$3 scope_approved=$4 line round_one_head="" round_one_ref="" last_ref="" sha_tree=""
  local widened="" last_head="" clean=no is_sha_in_clone=true round_one_usable=false last_round_usable=false
  printf '%s' "$rounds" | grep -Eqx '[1-9][0-9]*' || { echo "ready-receipt: --rounds is a count of topic rounds" >&2; exit 2; }
  [ "$rounds" -le "$MAX_ROUNDS" ] || { echo "ready-receipt: --rounds is at most $MAX_ROUNDS: past round $MAX_ROUNDS the fixes keep making findings, so stop and ask the user whether the approach is wrong" >&2; exit 2; }
  printf '%s' "$open" | grep -Eqx '[0-9]+' || { echo "ready-receipt: --open is a count" >&2; exit 2; }
  case "$size" in '' | small | full) ;; *) echo "ready-receipt: --size is small or full" >&2; exit 2 ;; esac
  [ -n "$pass_dir" ] || { echo "ready-receipt: --pass <dir> is required: the folder of the pass's reviews and verdict blocks" >&2; exit 2; }
  [ -d "$pass_dir" ] || { echo "ready-receipt: no pass folder $pass_dir" >&2; exit 2; }
  repo_root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "ready-receipt: run it from the repo the pass reviewed" >&2; exit 2; }
  regenerated_dir=$(mktemp -d)
  trap 'rm -rf "$regenerated_dir"' EXIT

  # Every check whose input exists runs, so one refusal lists all that is missing; a check
  # needing a head or a folder that is not usable is skipped, its cause being listed already.
  check_review round-1
  round_one_usable=$review_usable
  last_round_usable=$review_usable
  git -C "$repo_root" cat-file -e "$sha^{commit}" 2>/dev/null || { record_problem "commit $sha is not in this clone"; is_sha_in_clone=false; }
  if $round_one_usable; then
    round_one_head=$(get_review_head round-1)
    round_one_ref=$(get_review_ref round-1)
    last_head=$round_one_head
    last_ref=$round_one_ref
  fi
  if sha_tree=$(git -C "$repo_root" rev-parse -q --verify "$sha^{tree}" 2>/dev/null); then
    if ! bash "$scripts_dir/self-correct-record.sh" check "$sha_tree" > /dev/null 2>&1; then
      record_problem "no kc-process:self-correct record for this content (tree $sha_tree): run /kc-process:self-correct on it, or on what changed since its last record, then write the receipt"
    fi
  fi
  if [ "$rounds" -gt 1 ]; then
    check_fix_rounds "$rounds" "$round_one_head" "$round_one_ref"
    last_round_usable=$review_usable
  fi
  if $is_sha_in_clone && [ -n "$last_head" ]; then
    git -C "$repo_root" merge-base --is-ancestor "$last_head" "$sha" 2>/dev/null \
      || record_problem "$sha does not descend from round $rounds's head (a rebase or reset since): that round reviewed another diff; run the pass again"
  fi
  if $is_sha_in_clone && [ -n "$round_one_ref" ] && { ! is_content_of_sha "$round_one_ref" || [ "$open" != 0 ]; }; then
    check_fixes_record "$round_one_ref" "$open"
  fi
  if $is_sha_in_clone && $round_one_usable && ! $preflight; then
    widened=$(get_widened_footprint "$round_one_ref")
    if [ -n "$widened" ] && [ -z "$scope_approved" ]; then
      record_problem "the fixes reach past round 1's diff; show the user these and pass their words as --scope-approved \"<their words>\":"
      while IFS= read -r line; do record_problem "  $line"; done <<< "$widened"
    fi
  fi
  local is_last_round_head=false has_nothing_open=false last_round_found_nothing=false failing_blocks broken_uses has_no_failing_blocks=false has_no_broken_uses=false is_settled_after_last_round=false is_last_allowed_round=false has_final_record=false finding_count last_round_size problems_before_settlement
  if $is_sha_in_clone && [ -n "$last_ref" ] && is_content_of_sha "$last_ref"; then is_last_round_head=true; fi
  [ "$open" = 0 ] && has_nothing_open=true
  if $last_round_usable; then
    failing_blocks=$(count_failing_blocks "round-$rounds")
    broken_uses=$(count_broken_uses "round-$rounds")
    [ "$failing_blocks" -eq 0 ] && has_no_failing_blocks=true
    [ "$broken_uses" -eq 0 ] && has_no_broken_uses=true
    $has_no_failing_blocks && $has_no_broken_uses && last_round_found_nothing=true
    [ "$rounds" -eq "$MAX_ROUNDS" ] && is_last_allowed_round=true
    [ -f "$pass_dir/final.txt" ] && has_final_record=true
    if $is_last_allowed_round && ! $last_round_found_nothing && $has_final_record && $is_sha_in_clone; then
      finding_count=$(count_round_findings "round-$rounds")
      last_round_size=$(count_changed_lines "$regenerated_dir/round-$rounds.diff")
      problems_before_settlement=${#problems[@]}
      check_final_settlement "$finding_count" "$last_round_size"
      [ "${#problems[@]}" -gt "$problems_before_settlement" ] || is_settled_after_last_round=true
    fi
  fi
  $preflight || check_unanswered_comments
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "ready-receipt: refused; the pass folder does not show the pass ran in full (every problem found is listed):" >&2
    printf '  %s\n' "${problems[@]}" >&2
    exit 1
  fi
  if $preflight; then
    echo "ready-receipt: preflight ok: the pass folder's records are well formed (shape only; the real write also asks the PR host about unanswered comments and checks the fixes' risk)"
    exit 0
  fi
  if $has_nothing_open && { { $is_last_round_head && $last_round_found_nothing; } || $is_settled_after_last_round; }; then
    clean=yes
  fi
  {
    printf 'sha=%s\ndate=%s\nrounds=%s\nopen=%s\nclean=%s\npass=%s\ntree=%s\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$rounds" "$open" "$clean" "$pass_dir" "$sha_tree"
    printf 'review_mode=%s\n' "$(get_review_meta "round-$rounds" REVIEW_MODE || true)" | sed 's/=$/=parallel/'
    [ -z "$size" ] || printf 'size=%s\n' "$size"
    ! $is_settled_after_last_round || printf 'settled=final.txt\n'
    [ -z "$widened" ] || printf 'scope_approved=%s\n' "$scope_approved"
  } > "$receipts_dir/$sha"
  # Kept by content too, so another commit of the same tree finds it (see check_receipt).
  cp "$receipts_dir/$sha" "$receipts_dir/tree-$sha_tree"
}

# Records a problem per PR comment its author has not answered (nothing when there is no PR or no
# network: the script prints a note and passes).
check_unanswered_comments() {
  local unanswered comment_line
  unanswered=$("$reviewer_scripts/unanswered-pr-comments.sh") && return 0
  record_problem "the PR has comments its author has not answered (read each, fix or reply, then write the receipt):"
  while IFS= read -r comment_line; do record_problem "  $comment_line"; done <<< "$unanswered"
}

# Refuses (exit 1) while the branch's PR has review comments no reply from its author follows.
refuse_unanswered_comments() {
  local unanswered
  unanswered=$("$reviewer_scripts/unanswered-pr-comments.sh") && return 0
  echo "ready-receipt: refused; the PR has comments its author has not answered (read each, fix or reply, then write the receipt):" >&2
  printf '%s\n' "$unanswered" | sed 's/^/  /' >&2
  exit 1
}

# Prints the file $2 has at commit or tree $1, or nothing when it has none.
show_file_at() { git show "$1:$2" 2>/dev/null || true; }

readonly MAX_MERGE_DEPTH=5 # a chain of default-branch merges is checked link by link, this many deep
readonly MERGE_COMMIT_FIELDS=3 # `rev-list --parents` prints a merge as its sha and its two parents
readonly CONFLICT_MARKER_LINE='^(<<<<<<<|=======|>>>>>>>)'
readonly VERSION_FIELD_LINE='^[[:space:]]*"version"[[:space:]]*:'
readonly SEMVER_PATTERN='[0-9]+\.[0-9]+\.[0-9]+'

mask_versions() { sed -E "s/$SEMVER_PATTERN/V/g"; }

# Succeeds when file $3 is the same in merge commit $1 and in git's own merge tree $2, except for what a
# resolution may change: the "version" lines of a plugin.json, and the version numbers and order of the
# entries of a CHANGELOG.md. Any other file fails.
is_resolution_only() {
  local merge_sha=$1 auto_merge_tree=$2 changed_path=$3
  case "$(basename "$changed_path")" in
    plugin.json)
      diff -q <(show_file_at "$auto_merge_tree" "$changed_path" | grep -Ev "$VERSION_FIELD_LINE|$CONFLICT_MARKER_LINE") \
        <(show_file_at "$merge_sha" "$changed_path" | grep -Ev "$VERSION_FIELD_LINE") > /dev/null ;;
    CHANGELOG.md)
      diff -q <(show_file_at "$auto_merge_tree" "$changed_path" | grep -Ev "$CONFLICT_MARKER_LINE" | mask_versions | sort) \
        <(show_file_at "$merge_sha" "$changed_path" | mask_versions | sort) > /dev/null ;;
    *) return 1 ;;
  esac
}

# Succeeds when merge commit $1 is what git makes of its parent $2 (with the clean receipt) and its parent
# $3 (a commit the default branch has), so it brings nothing of its own: its tree equals `git merge-tree`
# of the two (git 2.38 or later; with an older git nothing is trivial), except for what is_resolution_only allows.
is_trivial_default_merge() {
  local merge_sha=$1 clean_parent=$2 default_parent=$3 default_ref merge_tree_output auto_merge_tree conflicted_paths drifted_paths changed_path
  default_ref=$(get_default_branch_ref .)
  [ -n "$default_ref" ] && git merge-base --is-ancestor "$default_parent" "$default_ref" 2>/dev/null || return 1
  # Exit 1 is a merge with conflicts: its tree (markers in the files) is still the first line, then the conflicted paths.
  merge_tree_output=$(git merge-tree --write-tree --name-only --no-messages "$clean_parent" "$default_parent" 2>/dev/null) || true
  auto_merge_tree=$(head -n 1 <<< "$merge_tree_output")
  is_full_sha "$auto_merge_tree" || return 1
  # A conflicted path counts even when the merge committed git's own markers, so it never matches by accident.
  conflicted_paths=$(sed -n '2,/^$/p' <<< "$merge_tree_output")
  drifted_paths=$(git -c core.quotepath=off diff --name-only "$auto_merge_tree" "$merge_sha")
  while IFS= read -r changed_path; do
    is_resolution_only "$merge_sha" "$auto_merge_tree" "$changed_path" || return 1
  done < <(printf '%s\n%s\n' "$conflicted_paths" "$drifted_paths" | grep -v '^$' | sort -u)
}

merge_depth=0
# Succeeds when <sha> is a merge of the default branch into a commit with a clean receipt (or into
# such a merge) that adds nothing of its own: the review of the clean parent still covers it.
is_clean_default_merge() {
  local sha=$1 parents parent_pair clean_parent default_parent found_clean_parent=false
  [ "$merge_depth" -lt "$MAX_MERGE_DEPTH" ] || return 1
  # shellcheck disable=SC2207 # a line of full SHAs
  parents=($(git rev-list --parents -n 1 "$sha" 2>/dev/null)) || return 1
  [ "${#parents[@]}" -eq "$MERGE_COMMIT_FIELDS" ] || return 1
  merge_depth=$((merge_depth + 1))
  for parent_pair in "${parents[1]} ${parents[2]}" "${parents[2]} ${parents[1]}"; do
    read -r clean_parent default_parent <<< "$parent_pair"
    if check_receipt "$clean_parent" --clean > /dev/null 2>&1 && is_trivial_default_merge "$sha" "$clean_parent" "$default_parent"; then
      found_clean_parent=true
      break
    fi
  done
  merge_depth=$((merge_depth - 1))
  $found_clean_parent
}

# Succeeds when <sha> has a receipt that is clean.
has_clean_receipt() {
  local file
  file=$(find_receipt_file "$1") || return 1
  grep -qx 'clean=yes' "$file"
}

# Prints the path of <sha>'s pass receipt: its own file, else the one kept for the same content (its
# tree) under another commit. Fails when there is neither.
find_receipt_file() {
  local tree
  if [ -f "$receipts_dir/$1" ]; then
    printf '%s\n' "$receipts_dir/$1"
    return 0
  fi
  tree=$(git rev-parse -q --verify "$1^{tree}" 2>/dev/null) || return 1
  [ -f "$receipts_dir/tree-$tree" ] || return 1
  printf '%s\n' "$receipts_dir/tree-$tree"
}

# Prints <sha>'s receipt, or fails when it has none or, with --pass, when it
# is for the checklist alone. With --clean, a merge of the default branch that
# adds nothing to a clean head is clean with no receipt of its own.
check_receipt() {
  local receipt pass_only=false clean_only=false
  case "${*:2}" in
    '') ;;
    --pass) pass_only=true ;;
    --clean) clean_only=true ;;
    *) usage ;;
  esac
  if $clean_only && ! has_clean_receipt "$1"; then
    is_clean_default_merge "$1" || return 1
    printf 'sha=%s\nclean=yes\nmerged=default-branch\n' "$1"
    return 0
  fi
  receipt=$(find_receipt_file "$1") || return 1
  if $pass_only && grep -qx 'checklist=walked' "$receipt"; then
    return 1
  fi
  cat "$receipt"
}

# Succeeds when the repo's hand-off checklist opens with front matter holding
# `<key>: true` (ledger: true, public: true).
is_checklist_flag_set() {
  local key=$1 checklist
  checklist="$(git rev-parse --show-toplevel 2>/dev/null)/.claude/hand-off-checklist.md"
  [ -r "$checklist" ] || return 1
  awk -v key="$key" '{ is_first_line = (NR == 1); is_delimiter = ($0 == "---") }
       is_first_line && !is_delimiter { exit }
       is_first_line { next }
       is_delimiter { exit }
       $0 ~ "^" key ":[[:space:]]*true[[:space:]]*$" { found = 1; exit }
       END { exit !found }' "$checklist"
}

# Refuses the checklist receipt unless the look-back's ledger passes: every
# piece of feedback the session got has a verdict, and each lesson's rule is
# added by this PR (or a *.diff beside the ledger), and each covered rule
# existed before it. Needed when the checklist asks for it; checked whenever
# one is given.
check_ledger() {
  local dir=$1 root default_branch base diffs=() lesson_diff rules_dirs=() sibling_rules
  if [ -z "$dir" ]; then
    is_checklist_flag_set ledger || return 0
    echo "ready-receipt: this repo's checklist has ledger: true; pass --ledger <dir> with feedback.tsv and ledger.tsv from feedback-ledger.sh" >&2
    exit 1
  fi
  [ -r "$dir/feedback.tsv" ] && [ -r "$dir/ledger.tsv" ] || { echo "ready-receipt: $dir needs feedback.tsv and ledger.tsv" >&2; exit 1; }
  root=$(git rev-parse --show-toplevel 2>/dev/null) || { echo "ready-receipt: run it from the repo the PR is in" >&2; exit 2; }
  default_branch=$(git -C "$root" symbolic-ref -q --short refs/remotes/origin/HEAD 2>/dev/null || echo main)
  base=$(git -C "$root" merge-base "$default_branch" "$sha" 2>/dev/null) || { echo "ready-receipt: $sha shares no commit with $default_branch" >&2; exit 1; }
  ledger_work=$(mktemp -d)
  trap 'rm -rf "$ledger_work"' EXIT
  git -C "$root" diff --no-color --no-ext-diff "$base" "$sha" > "$ledger_work/pr.diff"
  # A public repo's own diff must also name no client term (feedback-ledger.sh --public-diff).
  if is_checklist_flag_set public; then
    diffs=(--public-diff "$ledger_work/pr.diff")
  else
    diffs=(--diff "$ledger_work/pr.diff")
  fi
  for lesson_diff in "$dir"/*.diff; do
    [ -e "$lesson_diff" ] && diffs+=(--diff "$lesson_diff")
  done
  # The rules as they were before this PR, so a rule it adds can't count as covered.
  mkdir "$ledger_work/rules-before"
  git -C "$root" archive "$base" | tar -x -C "$ledger_work/rules-before"
  rules_dirs=(--rules "$ledger_work/rules-before")
  for sibling_rules in "$dir"/*/; do
    [ -d "$sibling_rules" ] && rules_dirs+=(--rules "$sibling_rules")
  done
  if ! bash "$scripts_dir/feedback-ledger.sh" check "$dir/feedback.tsv" "$dir/ledger.tsv" "${diffs[@]}" "${rules_dirs[@]}" >&2; then
    echo "ready-receipt: the look-back's ledger is incomplete; give every listed item a verdict" >&2
    exit 1
  fi
}

readonly CHECKLIST_PATH=.claude/hand-off-checklist.md
readonly TAB=$'\t'

# Prints each box's text (a `- [ ]` line) of the checklist on stdin.
list_boxes() {
  sed -nE 's/^[[:space:]]*- \[[ xX]\][[:space:]]*(.*[^[:space:]])[[:space:]]*$/\1/p'
}

# Prints one `verdict<TAB>reason<TAB>text` line per graded box (`- [PASS] text`,
# `- [FAIL] text`, `- [N/A: reason] text`) of the file on stdin.
list_graded() {
  sed -nE "s/^[[:space:]]*- \\[(PASS|FAIL|N\\/A)(:[[:space:]]*([^]]*))?\\][[:space:]]*(.*[^[:space:]])[[:space:]]*\$/\\1${TAB}\\3${TAB}\\4/p"
}

# Prints the recorded verdict for <box> from the graded lines in $1: its
# verdict, or MISSING; N/A with no reason is NA-NO-REASON. A graded line names
# the box by its full text or a prefix of 20+ characters.
grade_box() {
  local graded=$1 box=$2 line
  line=$(printf '%s\n' "$graded" | BOX="$box" awk -F '\t' '
    { g = $3 }
    g == ENVIRON["BOX"] || (length(g) >= 20 && index(ENVIRON["BOX"], g) == 1) { print $1 "\t" $2; exit }')
  if [ -z "$line" ]; then echo MISSING; return; fi
  case "$line" in
    "N/A$TAB") echo NA-NO-REASON ;;
    *) printf '%s\n' "${line%%"$TAB"*}" ;;
  esac
}

write_verdicts() {
  local sha=$1 graded_file=$2 task=$3 repo blob=none text graded="" box verdict out=$receipts_dir/$1.checklist
  repo=$(git rev-parse --show-toplevel 2>/dev/null) || repo=""
  if [ -n "$repo" ] && blob=$(git -C "$repo" rev-parse -q --verify "$sha:$CHECKLIST_PATH" 2>/dev/null); then
    text=$(git -C "$repo" show "$sha:$CHECKLIST_PATH")
  else
    blob=none
    text=""
  fi
  if [ -n "$graded_file" ]; then
    [ -r "$graded_file" ] || { echo "ready-receipt: no graded checklist $graded_file" >&2; exit 2; }
    graded=$(list_graded < "$graded_file")
  fi
  {
    printf 'sha=%s\ndate=%s\nblob=%s\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$blob"
    [ -z "$task" ] || printf 'task=%s\n' "$task"
    while IFS= read -r box; do
      [ -n "$box" ] || continue
      verdict=$(grade_box "$graded" "$box")
      printf 'box\t%s\t%s\n' "$verdict" "$box"
    done < <(printf '%s\n' "$text" | list_boxes)
  } > "$out"
  if [ "$blob" = none ] && [ -n "$graded_file" ]; then
    echo "ready-receipt: $sha has no $CHECKLIST_PATH; nothing to grade (recorded with no boxes)" >&2
  fi
  if ! unmet=$(print_unmet "$out"); then
    echo "ready-receipt: verdicts recorded, but these boxes are unmet and the hand-off guard will block:" >&2
    printf '%s\n' "$unmet" | sed 's/^/  /' >&2
  fi
  echo "checklist verdicts written: $out"
}

# Prints one line per unmet box in a verdicts file; fails when there is one.
print_unmet() {
  local lines
  lines=$(awk -F '\t' '
    $1 != "box" || $2 == "PASS" || $2 == "N/A" { next }
    { t = substr($3, 1, 80) }
    $2 == "FAIL" { print "FAIL: " t; next }
    $2 == "NA-NO-REASON" { print "N/A without a reason: " t; next }
    { print "no verdict: " t }' "$1")
  [ -z "$lines" ] || { printf '%s\n' "$lines"; return 1; }
}

# Copies the pass's verdicts to <sha> (a fix commit after it) when the checklist is unchanged.
inherit_verdicts() {
  local from=$1 to=$2 repo blob stored
  [ -f "$receipts_dir/$from.checklist" ] || return 0
  repo=$(git rev-parse --show-toplevel 2>/dev/null) || return 0
  blob=$(git -C "$repo" rev-parse -q --verify "$to:$CHECKLIST_PATH" 2>/dev/null) || blob=none
  stored=$(sed -n 's/^blob=//p' "$receipts_dir/$from.checklist")
  [ "$blob" = "$stored" ] || return 0
  sed "s/^sha=.*/sha=$to/" "$receipts_dir/$from.checklist" > "$receipts_dir/$to.checklist"
}

# check <sha> --checklist [--repo <dir>]
check_verdicts() {
  local sha=$1 repo="" boxes_count
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --repo) [ "$#" -ge 2 ] || usage; repo=$2; shift 2 ;;
      *) usage ;;
    esac
  done
  local sidecar=$receipts_dir/$sha.checklist
  if [ -n "$repo" ] && git -C "$repo" cat-file -e "$sha^{commit}" 2>/dev/null; then
    git -C "$repo" rev-parse -q --verify "$sha:$CHECKLIST_PATH" >/dev/null 2>&1 || return 0
    if [ ! -f "$sidecar" ]; then
      boxes_count=$(git -C "$repo" show "$sha:$CHECKLIST_PATH" | list_boxes | grep -c . || true)
      echo "no verdicts recorded for the $boxes_count boxes of $CHECKLIST_PATH"
      return 1
    fi
  else
    [ -f "$sidecar" ] || return 0
  fi
  print_unmet "$sidecar"
}

check_task_verdicts() {
  local key=$1 file found=""
  for file in "$receipts_dir"/*.checklist; do
    [ -f "$file" ] || continue
    grep -qFx "task=$key" "$file" || continue
    if [ -z "$found" ] || [ "$file" -nt "$found" ]; then found=$file; fi
  done
  if [ -z "$found" ]; then
    echo "no checklist receipt names $key"
    return 1
  fi
  print_unmet "$found"
}

write_receipt() {
  local rounds="" open="" after="" size="" scope_approved="" checklist=false ledger_dir="" verdicts="" task="" body_changed=false after_tree
  shift
  pass_dir=""
  preflight=false
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --checklist) checklist=true; shift ;;
      --ledger) [ "$#" -ge 2 ] || usage; ledger_dir=$2; shift 2 ;;
      --rounds) rounds=$2; shift 2 ;;
      --open) open=$2; shift 2 ;;
      --size) size=$2; shift 2 ;;
      --after) after=$2; shift 2 ;;
      --body-changed) body_changed=true; shift ;;
      --pass) pass_dir=$2; shift 2 ;;
      --scope-approved) scope_approved=$2; shift 2 ;;
      --verdicts) [ "$#" -ge 2 ] || usage; verdicts=$2; shift 2 ;;
      --preflight) preflight=true; shift ;;
      --task) [ "$#" -ge 2 ] || usage; task=$2; shift 2 ;;
      *) usage ;;
    esac
  done
  if [ -n "$ledger_dir" ] && ! $checklist; then
    echo "ready-receipt: --ledger goes with --checklist" >&2
    exit 2
  fi
  if $body_changed && [ -z "$after" ]; then
    echo "ready-receipt: --body-changed goes with --after" >&2
    exit 2
  fi
  if $preflight && { $checklist || [ -n "$after$verdicts$task" ] || [ -z "$pass_dir" ]; }; then
    echo "ready-receipt: --preflight checks a pass: --rounds, --open and --pass, with no --checklist, --after, --verdicts or --task" >&2
    exit 2
  fi
  $preflight || mkdir -p "$receipts_dir"
  if [ -n "$verdicts$task" ] && ! $checklist && [ -z "$after$rounds$open$pass_dir$size" ]; then
    write_verdicts "$sha" "$verdicts" "$task"
    return
  fi
  if $checklist; then
    check_ledger "$ledger_dir"
    printf 'sha=%s\ndate=%s\nchecklist=walked\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" > "$receipts_dir/$sha"
  elif [ -n "$after" ]; then
    is_full_sha "$after" || { echo "ready-receipt: --after needs a full SHA" >&2; exit 2; }
    if ! check_receipt "$after" --pass >/dev/null; then
      echo "ready-receipt: $after has no pass receipt; run the pass first" >&2
      exit 1
    fi
    if ! git merge-base --is-ancestor "$after" "$sha" 2>/dev/null; then
      echo "ready-receipt: $sha does not descend from $after, so it holds more than fixes to that pass; run the pass on it" >&2
      exit 1
    fi
    if $body_changed && [ -z "$verdicts" ]; then
      echo "ready-receipt: the PR body or scope changed since the pass, so its hand-off checklist is graded again: pass --verdicts <graded checklist>" >&2
      exit 1
    fi
    after_tree=$(git rev-parse -q --verify "$sha^{tree}" 2>/dev/null) || after_tree=""
    has_clean_record=false
    if [ -n "$after_tree" ] && bash "$scripts_dir/self-correct-record.sh" check "$after_tree" --clean > /dev/null 2>&1; then has_clean_record=true; fi
    if ! is_clean_default_merge "$sha" && ! $has_clean_record; then
      echo "ready-receipt: $sha has no clean kc-process:self-correct record for its content (tree ${after_tree:-unknown}): review and fix the new content until clean, then write the receipt" >&2
      exit 1
    fi
    refuse_unanswered_comments
    ! is_clean_default_merge "$sha" || echo "ready-receipt: $sha only merges the default branch into a clean head, so it counts as clean: guard-merge.sh merges it with no new pass"
    printf 'sha=%s\ndate=%s\nafter=%s\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$after" > "$receipts_dir/$sha"
    [ -n "$verdicts$task" ] || $body_changed || inherit_verdicts "$after" "$sha"
  else
    write_pass_receipt "$rounds" "$open" "$size" "$scope_approved"
  fi
  [ -z "$verdicts$task" ] || write_verdicts "$sha" "$verdicts" "$task" >&2
  echo "receipt written: $receipts_dir/$sha"
  local dismissal
  for dismissal in "${dismissals[@]+"${dismissals[@]}"}"; do
    echo "dismissed: $dismissal"
  done
}

if [ "${1:-}" = help ] || [ "${1:-}" = --help ] || [ "${1:-}" = -h ]; then
  { awk '/^#   ready-receipt.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0"; print_formats; }
  exit 0
fi
[ "$#" -ge 2 ] || usage
action=$1
if [ "$action" = check-task ]; then
  check_task_verdicts "$2"
  exit
fi
sha=$2
shift 2
is_full_sha "$sha" || { echo "ready-receipt: <sha> must be a full 40-character SHA" >&2; exit 2; }

case "$action" in
  write) write_receipt "$sha" "$@" ;;
  check)
    if [ "${1:-}" = --checklist ]; then
      shift
      check_verdicts "$sha" "$@"
    else
      check_receipt "$sha" "$@"
    fi ;;
  *) usage ;;
esac

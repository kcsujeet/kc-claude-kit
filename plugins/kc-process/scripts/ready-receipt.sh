#!/usr/bin/env bash
# Writes and checks the receipts of kc-process:ready-for-human-review: one file per commit
# handed over, named by its full SHA, under
# ${KC_READY_DIR:-$HOME/.claude/ready-for-human-review}. guard-hand-off.sh lets a
# PR go to review only when its head commit has one.
#
#   ready-receipt.sh write <sha> [--rounds <n>] [--open <n>] [--pass <dir>] [--size small|full]
#       After a pass. It checks two things only: the pushed content is the reviewed content
#       (kc-process:self-correct left a record for <sha>'s tree: self-correct-record.sh check
#       <tree of sha>), and nothing is open (the record's open=, or --open, is 0, and no PR
#       comment is unanswered, below). The pass folder is not read again: self-correct-record.sh
#       write, the round close, ran every check of it once. --rounds, --open and --pass default
#       to the record's. The receipt records clean=yes only when the record is clean and nothing is
#       open; guard-merge.sh merges only a clean head. A commit's tree is the content, so a record
#       made before the commit, on the working tree, matches the commit. The receipt names the tree
#       (tree=), and is also kept under tree-<tree>: another commit of the same content (an amend,
#       a rebase, a squash) finds it, so check answers for content, not only for the one SHA.
#       --no-video "<words>" records the person's no to a walkthrough video, word for word, as
#       no-video=<words>: check-pr-body.sh then lets a description with no video through (it asks for
#       one only when the branch changes a rendered UI file). An --after receipt keeps the pass's.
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
#   ready-receipt.sh help
#       Prints this text.
#
# A write of a pass or an --after receipt is also refused while the PR has a comment its author has
# not answered (unanswered-pr-comments.sh: inline and top-level; top-level comments from bot accounts are skipped); with no
# PR or no network that check prints a note and passes. Run it from the repo root; the commits must
# be in the local clone.
set -euo pipefail

receipts_dir=${KC_READY_DIR:-$HOME/.claude/ready-for-human-review}
scripts_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/kit-path.sh
. "$scripts_dir/lib/kit-path.sh"
reviewer_scripts=$(kit_plugin_root kc-reviewer || echo /nonexistent)/scripts
# shellcheck source=lib/hook-input.sh
. "$scripts_dir/lib/hook-input.sh"

usage() {
  awk '/^#   ready-receipt.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0" >&2
  exit 2
}

is_full_sha() {
  grep -Eqx '[0-9a-f]{40}' <<< "$1"
}

problems=()
record_problem() { problems+=("$1"); }

# Prints a field of a self-correct record ($1 the record text, $2 the key).
get_record_field() { printf '%s\n' "$1" | sed -n "s/^$2=//p" | head -n 1; }

write_pass_receipt() {
  local rounds=$1 open=$2 size=$3 sha_tree record="" clean=no
  [ -z "$rounds" ] || grep -Eqx '[1-9][0-9]*' <<< "$rounds" || { echo "ready-receipt: --rounds is a count of topic rounds" >&2; exit 2; }
  [ -z "$open" ] || grep -Eqx '[0-9]+' <<< "$open" || { echo "ready-receipt: --open is a count" >&2; exit 2; }
  case "$size" in '' | small | full) ;; *) echo "ready-receipt: --size is small or full" >&2; exit 2 ;; esac
  git rev-parse --show-toplevel >/dev/null 2>&1 || { echo "ready-receipt: run it from the repo the pass reviewed" >&2; exit 2; }
  if ! sha_tree=$(git rev-parse -q --verify "$sha^{tree}" 2>/dev/null); then
    echo "ready-receipt: refused; commit $sha is not in this clone" >&2
    exit 1
  fi
  if ! record=$(bash "$scripts_dir/self-correct-record.sh" check "$sha_tree" 2>/dev/null); then
    record_problem "no kc-process:self-correct record for this content (tree $sha_tree): the pushed content is not the reviewed content; run /kc-process:self-correct on it, or on what changed since its last record, then write the receipt"
  fi
  [ -n "$rounds" ] || rounds=$(get_record_field "$record" rounds)
  [ -n "$open" ] || open=$(get_record_field "$record" open)
  [ -n "$pass_dir" ] || pass_dir=$(get_record_field "$record" pass)
  [ -n "$size" ] || size=$(get_record_field "$record" size)
  check_unanswered_comments
  if [ "${#problems[@]}" -gt 0 ]; then
    echo "ready-receipt: refused (every problem found is listed):" >&2
    printf '  %s\n' "${problems[@]}" >&2
    exit 1
  fi
  if [ "$(get_record_field "$record" clean)" = yes ] && [ "${open:-0}" = 0 ]; then clean=yes; fi
  {
    printf 'sha=%s\ndate=%s\nrounds=%s\nopen=%s\nclean=%s\npass=%s\ntree=%s\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$rounds" "${open:-0}" "$clean" "$pass_dir" "$sha_tree"
    [ -z "$size" ] || printf 'size=%s\n' "$size"
    [ -z "$no_video_words" ] || printf 'no-video=%s\n' "$no_video_words"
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
  local rounds="" open="" after="" size="" checklist=false ledger_dir="" verdicts="" task="" body_changed=false after_tree
  shift
  pass_dir=""
  no_video_words=""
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
      --no-video) [ "$#" -ge 2 ] && [ -n "$2" ] || usage; no_video_words=$(printf '%s' "$2" | tr '\n\r' '  '); shift 2 ;;
      --verdicts) [ "$#" -ge 2 ] || usage; verdicts=$2; shift 2 ;;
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
  mkdir -p "$receipts_dir"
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
    [ -n "$no_video_words" ] || no_video_words=$(sed -n 's/^no-video=//p' "$(find_receipt_file "$after")" | head -n 1)
    printf 'sha=%s\ndate=%s\nafter=%s\n' "$sha" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$after" > "$receipts_dir/$sha"
    [ -z "$no_video_words" ] || printf 'no-video=%s\n' "$no_video_words" >> "$receipts_dir/$sha"
    [ -n "$verdicts$task" ] || $body_changed || inherit_verdicts "$after" "$sha"
  else
    write_pass_receipt "$rounds" "$open" "$size"
  fi
  [ -z "$verdicts$task" ] || write_verdicts "$sha" "$verdicts" "$task" >&2
  echo "receipt written: $receipts_dir/$sha"
}

if [ "${1:-}" = help ] || [ "${1:-}" = --help ] || [ "${1:-}" = -h ]; then
  awk '/^#   ready-receipt.sh/ { show = 1 } show && /^#$/ { exit } show { sub(/^# ?/, ""); print }' "$0"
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

#!/usr/bin/env bash
# Scenarios behind lesson-examples.tsv. Each sc_<name> <fail|pass> builds its inputs in a fresh scratch folder, runs the
# lesson's real check on them and prints its output; the exit status is the check's (0 = the check accepts the input).
# Sourced by lesson-examples.test.sh, which sets KIT (the repo root) and EXAMPLES (this folder).

run_git() { git -c user.name=t -c user.email=t@example.test "$@"; }
make_work_dir() { mktemp -d "${TMPDIR:-/tmp}/lesson-example.XXXXXX"; }
fence=$(printf '\140\140\140')

# --- a reviewer's misses counted against known defects: review-recall.sh -----------------------------------------
sc_recall() {
  local mode=$1 work case_name location case_dir
  work=$(make_work_dir)
  for case_dir in "$KIT"/plugins/kc-reviewer/tests/recall/cases/*/; do
    case_name=$(basename "$case_dir")
    if [ "$mode" = fail ] && [ "$case_name" = cast-silences-type ]; then continue; fi
    mkdir -p "$work/verdicts/$case_name"
    location=$(cut -f1 "$case_dir/expected.tsv" | head -n 1)
    printf 'REVIEW: bugs-1\nFINDINGS:\n- 🟠 %s (correctness): a finding here\n' "$location" > "$work/verdicts/$case_name/bugs-1.txt"
  done
  bash "$KIT/plugins/kc-reviewer/scripts/review-recall.sh" score "$KIT/plugins/kc-reviewer/tests/recall/cases" "$work/verdicts" --min 100 2>&1
}

# --- every push needs a clean record: guard-hand-off.sh -----------------------------------------------------------
sc_push_guard() {
  local mode=$1 work repo tree output
  work=$(make_work_dir); repo="$work/repo"
  export KC_SELF_CORRECT_DIR="$work/records" KC_READY_DIR="$work/receipts"
  mkdir -p "$KC_SELF_CORRECT_DIR" "$KC_READY_DIR"
  git init -q --bare "$work/remote.git"
  git init -q -b main "$repo"
  run_git -C "$repo" commit -q --allow-empty -m first
  git -C "$repo" remote add origin "$work/remote.git"
  git -C "$repo" push -q origin main:main main:existing
  git -C "$repo" checkout -q -b feature-x
  run_git -C "$repo" commit -q --allow-empty -m second
  tree=$(git -C "$repo" rev-parse 'HEAD^{tree}')
  if [ "$mode" = pass ]; then printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"; fi
  output=$(jq -n --arg c 'git push origin HEAD:existing' --arg d "$repo" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}' | bash "$KIT/plugins/kc-process/scripts/guard-hand-off.sh" 2>&1)
  printf '%s\n' "$output"
  ! printf '%s' "$output" | grep -q '"permissionDecision":"deny"'
}

# --- a receipt for later content needs the record: ready-receipt.sh --after ---------------------------------------
sc_receipt_after() {
  local mode=$1 work repo first_sha second_sha tree
  work=$(make_work_dir); repo="$work/repo"
  export KC_SELF_CORRECT_DIR="$work/records" KC_READY_DIR="$work/receipts"
  mkdir -p "$KC_SELF_CORRECT_DIR" "$KC_READY_DIR"
  git init -q -b main "$repo"
  printf 'one\n' > "$repo/a.txt" && run_git -C "$repo" add -A && run_git -C "$repo" commit -q -m first
  first_sha=$(git -C "$repo" rev-parse HEAD)
  printf 'two\n' >> "$repo/a.txt" && run_git -C "$repo" commit -q -am second
  second_sha=$(git -C "$repo" rev-parse HEAD)
  tree=$(git -C "$repo" rev-parse 'HEAD^{tree}')
  printf 'sha=%s\nrounds=2\nopen=0\nclean=yes\n' "$first_sha" > "$KC_READY_DIR/$first_sha"
  if [ "$mode" = pass ]; then printf 'tree=%s\nrounds=1\nopen=0\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"; fi
  (cd "$repo" && bash "$KIT/plugins/kc-process/scripts/ready-receipt.sh" write "$second_sha" --after "$first_sha" 2>&1)
}

# --- a design is graded with evidence: check-shape.sh on the committed designs and on the skill's template ---------
sc_shape_design() {
  local mode=$1 design=$2 work from to text designs="$KIT/plugins/kc-engineer/tests/shape-designs"
  work=$(make_work_dir)
  cp "$designs/$design/shape.md" "$work/shape.md"
  if [ "$mode" = fail ]; then
    IFS=$'\t' read -r from to _ < "$designs/$design/lie.tsv"
    text=$(cat "$work/shape.md")
    printf '%s\n' "${text/"$from"/$to}" > "$work/shape.md"
  fi
  bash "$KIT/plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh" "$work/shape.md" --root "$designs/$design/repo" 2>&1
}
sc_shape_near_duplicate() { sc_shape_design "$1" near-duplicate-step; }
sc_shape_override_prop() { sc_shape_design "$1" single-purpose-override-prop; }
sc_shape_hand_rolled() { sc_shape_design "$1" hand-rolled-queue; }
sc_shape_derived() { sc_shape_design "$1" derived-at-read-time; }

extract_shape_template() { awk -v fence="$fence" '$0 == fence "markdown" { inside = 1; next } inside && $0 == fence { exit } inside' "$KIT/plugins/kc-engineer/skills/shape-the-change/SKILL.md"; }
sc_shape_blank() {
  local mode=$1 work; work=$(make_work_dir); mkdir -p "$work/root"
  extract_shape_template > "$work/shape.md"
  if [ "$mode" = fail ]; then sed -i.bak '/§SH10 /s/ | evidence: .*$//' "$work/shape.md"; fi
  bash "$KIT/plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh" "$work/shape.md" --root "$work/root" 2>&1
}
sc_shape_bare_na() {
  local mode=$1 work; work=$(make_work_dir); mkdir -p "$work/root"
  extract_shape_template > "$work/shape.md"
  if [ "$mode" = fail ]; then sed -i.bak '/§SH6 /s/evidence: .*$/evidence: n\/a/' "$work/shape.md"; fi
  bash "$KIT/plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh" "$work/shape.md" --root "$work/root" 2>&1
}

# --- design edits: guard-shape.sh; stacked findings: check-shape.sh --findings -------------------------------------
make_guard_shape_repo() {
  local repo="$1/shop"
  git init -q -b main "$repo"
  run_git -C "$repo" commit -q --allow-empty -m init
  git -C "$repo" checkout -q -b feature/change
  mkdir -p "$repo/.git/kc-shape/feature"
  printf '%s' "$repo"
}
run_guard_shape() {
  local output
  output=$(jq -n --arg p "$2" --arg d "$1" --arg t "${3:-}" '{tool_name:"Edit",cwd:$d,transcript_path:$t,tool_input:{file_path:$p}}' | bash "$KIT/plugins/kc-engineer/hooks/guard-shape.sh" 2>&1)
  printf '%s\n' "$output" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty' 2>/dev/null
  ! printf '%s' "$output" | grep -q '"permissionDecision":"deny"'
}
sc_guard_design_edit() {
  local mode=$1 work repo; work=$(make_work_dir); repo=$(make_guard_shape_repo "$work")
  local transcript="$work/session.jsonl"
  if [ "$mode" = pass ]; then
    { extract_shape_template; printf -- '- path: plugins/\n'; } > "$repo/.git/kc-shape/feature/change.md"
    # The approval counts only as the whole of a message the person typed after the task.
    { jq -nc '{type:"user",message:{role:"user",content:"add the pricing skill"}}'
      jq -nc '{type:"user",message:{role:"user",content:"shape B, ship it behind the pilot flag"}}'; } > "$transcript"
  fi
  run_guard_shape "$repo" "$repo/plugins/shop/skills/pricing/SKILL.md" "$transcript"
}
sc_guard_stacked() {
  local mode=$1 work repo; work=$(make_work_dir); repo=$(make_guard_shape_repo "$work")
  extract_shape_template > "$repo/.git/kc-shape/feature/change.md"
  printf 'checkout form\tlabel missing\ncheckout form\ttotal wrong\n' > "$repo/.git/kc-shape/feature/change.findings"
  if [ "$mode" = pass ]; then printf -- '- reopened: label missing and total wrong | the order model computes the total | approval: "yes, move the total to the model"\n' >> "$repo/.git/kc-shape/feature/change.md"; fi
  bash "$KIT/plugins/kc-engineer/skills/shape-the-change/scripts/check-shape.sh" "$repo/.git/kc-shape/feature/change.md" --root "$repo" --findings "$repo/.git/kc-shape/feature/change.findings" 2>&1
}

# --- test after the review is settled: guard-review-walk.sh on a pass round -------------------------------------
# run_qa_guard <mode> <case>: a QA receipt written into a self-correct round folder; in fail mode the content has
# no clean record (none, or one with a finding open), in pass mode a clean one. Prints the denial and exits 1 on deny.
run_qa_guard() {
  local mode=$1 qa_case=$2 work repo round tree payload output
  work=$(make_work_dir); repo="$work/repo"; round="$work/kc-pass-x/round-1"
  export KC_SELF_CORRECT_DIR="$work/records"
  mkdir -p "$round" "$KC_SELF_CORRECT_DIR"
  git init -q -b main "$repo"
  printf 'one\n' > "$repo/a.txt" && run_git -C "$repo" add -A && run_git -C "$repo" commit -q -m base
  tree=$(cd "$repo" && bash "$KIT/plugins/kc-reviewer/scripts/tree-hash.sh")
  if [ "$mode" = pass ]; then printf 'tree=%s\nclean=yes\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"
  elif [ "$qa_case" = open_record ]; then printf 'tree=%s\nopen=1\nclean=no\n' "$tree" > "$KC_SELF_CORRECT_DIR/$tree"; fi
  case "$qa_case" in
    redirect) payload=$(jq -cn --arg c "printf 'x' > $round/walk-receipt.tsv" --arg cwd "$repo" '{hook_event_name:"PreToolUse",cwd:$cwd,tool_name:"Bash",tool_input:{command:$c}}') ;;
    *) payload=$(jq -cn --arg f "$round/walk-receipt.tsv" --arg cwd "$repo" '{hook_event_name:"PreToolUse",cwd:$cwd,tool_name:"Write",tool_input:{file_path:$f,content:"x"}}') ;;
  esac
  # The test is on only when the review turned it on (qa-flag.sh); the passing twin does that after its clean record.
  export KC_QA_DIR="$work/qa"
  if [ "$mode" = pass ]; then (cd "$repo" && bash "$KIT/plugins/kc-reviewer/scripts/qa-flag.sh" on --own > /dev/null); fi
  output=$(printf '%s' "$payload" | bash "$KIT/plugins/kc-reviewer/scripts/guard-review-walk.sh")
  printf '%s\n' "$output"
  ! printf '%s' "$output" | grep -q '"permissionDecision":"deny"'
}
sc_qa_no_record() { run_qa_guard "$1" no_record; }
sc_qa_open_record() { run_qa_guard "$1" open_record; }
sc_qa_redirect() { run_qa_guard "$1" redirect; }

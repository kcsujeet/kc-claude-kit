#!/usr/bin/env bash
# Scenarios behind lesson-examples.tsv. Each sc_<name> <fail|pass> builds its inputs in a fresh scratch folder, runs the
# lesson's real check on them and prints its output; the exit status is the check's (0 = the check accepts the input).
# Sourced by lesson-examples.test.sh, which sets KIT (the repo root) and EXAMPLES (this folder).

run_git() { git -c user.name=t -c user.email=t@example.test "$@"; }
make_work_dir() { mktemp -d "${TMPDIR:-/tmp}/lesson-example.XXXXXX"; }
fence=$(printf '\140\140\140')

# --- review verdicts: verify-topic-blocks.sh on a scratch repo and round -------------------------------------------
# build_verify_round <work> <scenario> <mode>: a repo whose base has shop/total.sh lines 1-5 and whose head adds 6-8,
# a CLAUDE.md with two bold-led rules, and a round folder whose blocks pass; the scenario's verdict files replace them.
build_verify_round() {
  local work=$1 scenario=$2 mode=$3 repo="$1/repo" round="$1/round" base head_sha short_sha topic
  git init -q -b main "$repo"
  mkdir -p "$repo/shop" "$work/no-checklists"
  printf 'a\nb\nc\nd\ne\n' > "$repo/shop/total.sh"
  run_git -C "$repo" add -A && run_git -C "$repo" commit -q -m base
  base=$(run_git -C "$repo" rev-parse HEAD)
  printf 'f\ng\nh\n' >> "$repo/shop/total.sh"
  printf '# Rules\n\n- **Settings come from the environment first.** Read the variable, then the file.\n- **No raw SQL:** use the query builder.\n' > "$repo/CLAUDE.md"
  run_git -C "$repo" add -A && run_git -C "$repo" commit -q -m change
  head_sha=$(run_git -C "$repo" rev-parse HEAD)
  short_sha=$(run_git -C "$repo" rev-parse --short "$head_sha")
  mkdir -p "$round/verdicts"
  run_git -C "$repo" diff --src-prefix=a/ --dst-prefix=b/ "$base" "$head_sha" > "$round/review.diff"
  run_git -C "$repo" diff --name-only "$base" "$head_sha" > "$round/changed-files.txt"
  printf 'HEAD_SHA=%s\nBASE=%s\n' "$head_sha" "$base" > "$round/meta.env"
  export KC_TOPIC_CHECKLIST_ROOT="$work/no-checklists"
  for topic in $(bash "$KIT/plugins/kc-reviewer/scripts/select-topics.sh" "$round/review.diff" "$round/changed-files.txt" "$repo" | sed -n 's/^TOPICS=//p' | tr ',' ' '); do
    printf 'TOPIC: %s\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@%s and found nothing to fix\nFINDINGS:\n- none\n' "$topic" "$short_sha" > "$round/verdicts/$topic.txt"
  done
  [ ! -f "$round/verdicts/testing.txt" ] || printf 'TOPIC: testing\nSTATUS: PASS\ntests: bash tests/total.test.sh exit 0\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@%s and found nothing to fix\nFINDINGS:\n- none\n' "$short_sha" > "$round/verdicts/testing.txt"
  printf 'SCOPE:\nBOXES:\n- [N/A] §G1: a local diff, no other PR\n- [PASS] §G2: matches the title\n- [N/A] §G3: no linked issue\n- [N/A] §G4: read the diff whole\n- [PASS] §G5: weighed one other script\n- [PASS] §G12: read whole at the head: %s\n' "$(tr '\n' ' ' < "$round/changed-files.txt")" > "$round/verdicts/scope.txt"
  cp "$EXAMPLES/verify/$scenario/$mode"/*.txt "$round/verdicts/"
  # Fixture verdicts carry an @HEAD placeholder, replaced here with the scenario repo's short sha.
  sed -i.bak "s/@HEAD/@$short_sha/" "$round"/verdicts/*.txt && rm -f "$round"/verdicts/*.txt.bak
}
run_verify_scenario() {
  local work
  work=$(make_work_dir)
  build_verify_round "$work" "$1" "$2"
  bash "$KIT/plugins/kc-reviewer/scripts/verify-topic-blocks.sh" "$work/round" "$work/repo" 2>&1
}
sc_verify_v14() { run_verify_scenario v14 "$1"; }
sc_verify_v15() { run_verify_scenario v15 "$1"; }
sc_verify_v16() { run_verify_scenario v16 "$1"; }
sc_verify_status() { run_verify_scenario status "$1"; }
sc_verify_citation() { run_verify_scenario citation "$1"; }
sc_verify_tests_exit() { run_verify_scenario tests_exit "$1"; }

# --- a later round judged by the agent that wrote its fixes: self-correct-record.sh --------------------------------
sc_fresh_judge() {
  local mode=$1 work repo pass tree round judge
  work=$(make_work_dir); repo="$work/repo"; pass="$work/pass"
  export KC_SELF_CORRECT_DIR="$work/records"
  git init -q -b main "$repo"
  printf 'one\n' > "$repo/a.txt" && run_git -C "$repo" add -A && run_git -C "$repo" commit -q -m base
  printf 'two\n' >> "$repo/a.txt"
  tree=$(cd "$repo" && bash "$KIT/plugins/kc-reviewer/scripts/tree-hash.sh")
  for round in 1 2; do
    judge=reviewer-$round
    if [ "$round" = 2 ] && [ "$mode" = fail ]; then judge=writer-2; fi
    mkdir -p "$pass/round-$round/verdicts"
    printf 'REVIEWER: %s\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: swept\nFINDINGS:\n' "$judge" > "$pass/round-$round/verdicts/naming.txt"
    printf 'HEAD_SHA=%s\nTREE=%s\n' "$(git -C "$repo" rev-parse HEAD)" "$tree" > "$pass/round-$round/meta.env"
  done
  printf 'grepped unit surface growth: 0 hits\n' > "$pass/kaizen.txt"
  printf 'mechanical\ta.txt:1 rename\nwriter\t2\twriter-2\n' > "$pass/fixes.txt"
  (cd "$repo" && bash "$KIT/plugins/kc-process/scripts/self-correct-record.sh" write --rounds 2 --open 0 --pass "$pass" 2>&1)
}

# --- a reviewer's misses counted against known defects: review-recall.sh -----------------------------------------
sc_recall() {
  local mode=$1 work case_name location case_dir
  work=$(make_work_dir)
  for case_dir in "$KIT"/plugins/kc-reviewer/tests/recall/cases/*/; do
    case_name=$(basename "$case_dir")
    if [ "$mode" = fail ] && [ "$case_name" = cast-silences-type ]; then continue; fi
    mkdir -p "$work/verdicts/$case_name"
    location=$(cut -f1 "$case_dir/expected.tsv" | head -n 1)
    printf 'TOPIC: correctness\nSTATUS: FAIL\nBOXES:\n- [FAIL] §B1: %s a finding here\nFINDINGS:\n- %s a finding here\n' "$location" "$location" > "$work/verdicts/$case_name/correctness.txt"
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

# --- design edits and stacked findings: guard-shape.sh ------------------------------------------------------------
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
  output=$(jq -n --arg p "$2" --arg d "$1" '{tool_name:"Edit",cwd:$d,tool_input:{file_path:$p}}' | bash "$KIT/plugins/kc-engineer/hooks/guard-shape.sh" 2>&1)
  printf '%s\n' "$output" | jq -r '.hookSpecificOutput.permissionDecisionReason // empty' 2>/dev/null
  ! printf '%s' "$output" | grep -q '"permissionDecision":"deny"'
}
sc_guard_design_edit() {
  local mode=$1 work repo; work=$(make_work_dir); repo=$(make_guard_shape_repo "$work")
  if [ "$mode" = pass ]; then extract_shape_template > "$repo/.git/kc-shape/feature/change.md"; fi
  run_guard_shape "$repo" "$repo/plugins/shop/skills/pricing/SKILL.md"
}
sc_guard_stacked() {
  local mode=$1 work repo; work=$(make_work_dir); repo=$(make_guard_shape_repo "$work")
  extract_shape_template > "$repo/.git/kc-shape/feature/change.md"
  printf 'checkout form\tlabel missing\ncheckout form\ttotal wrong\n' > "$repo/.git/kc-shape/feature/change.findings"
  if [ "$mode" = pass ]; then printf -- '- reopened: label missing and total wrong | the order model computes the total | approval: "yes, move the total to the model"\n' >> "$repo/.git/kc-shape/feature/change.md"; fi
  run_guard_shape "$repo" "$repo/app/orders/fulfilment.ts"
}

# --- walk before grading: guard-review-walk.sh on a saved review ---------------------------------------------------
# run_walk_guard <mode> <payload kind>: a saved review of a changed source file, unwalked in fail mode and walked in pass
# mode, then one PreToolUse payload naming the review folder; prints the denial and exits 1 when the guard denies.
run_walk_guard() {
  local mode=$1 payload_kind=$2 work review payload output
  work=$(make_work_dir); review="$work/kc-review-abc123"
  mkdir -p "$review"
  printf -- '--- a/shop/checkout.rb\n+++ b/shop/checkout.rb\n@@ -0,0 +1 @@\n+x\n' > "$review/review.diff"
  printf 'shop/checkout.rb\n' > "$review/changed-files.txt"
  if [ "$mode" = pass ]; then printf 'env\tbin/review-env up\tGET /health 200\nshop/checkout.rb\tplaced an order\tPOST /orders 201\tstates: empty cart; two items\n' > "$review/walk-receipt.tsv"; fi
  case "$payload_kind" in
    reviewer) payload=$(jq -cn --arg p "DIFF_FILE=$review/review.diff, grade naming" '{hook_event_name:"PreToolUse",tool_name:"Agent",tool_input:{subagent_type:"kc-reviewer:reviewer",prompt:$p}}') ;;
    fallback) payload=$(jq -cn --arg p "Read agents/reviewer.md and grade clarity on $review/review.diff" '{hook_event_name:"PreToolUse",tool_name:"Agent",tool_input:{subagent_type:"general-purpose",prompt:$p}}') ;;
    record) payload=$(jq -cn --arg c "bash verify-topic-blocks.sh $review ." '{hook_event_name:"PreToolUse",tool_name:"Bash",tool_input:{command:$c}}') ;;
  esac
  output=$(cd "$work" && printf '%s' "$payload" | KC_REVIEW_DIR='' bash "$KIT/plugins/kc-reviewer/scripts/guard-review-walk.sh")
  printf '%s\n' "$output"
  ! printf '%s' "$output" | grep -q '"permissionDecision":"deny"'
}
sc_walk_reviewer() { run_walk_guard "$1" reviewer; }
sc_walk_fallback() { run_walk_guard "$1" fallback; }
sc_walk_record() { run_walk_guard "$1" record; }

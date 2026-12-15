#!/usr/bin/env bash
# Tests scripts/verify-topic-blocks.sh: the mechanical half of the verification record. Each case saves
# a round folder (review.diff, changed-files.txt, meta.env, verdicts/) for a real commit in a scratch
# repo and expects the problem lines, one per fault, or the passing verification block.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
scripts="$(dirname "$tests_dir")/scripts"
verify="$scripts/verify-topic-blocks.sh"
# The checklist cases set their own skills folder; the rest grade against an empty one.
mkdir -p "$work_dir/no-checklists"
export KC_TOPIC_CHECKLIST_ROOT="$work_dir/no-checklists"

repo="$work_dir/repo"
run_git() { git -C "$repo" -c user.name=t -c user.email=t@example.test "$@"; }
git init -q -b main "$repo"
mkdir -p "$repo/shop"
printf 'a\nb\nc\nd\ne\n' > "$repo/shop/total.sh"
run_git add -A && run_git commit -q -m base
base=$(run_git rev-parse HEAD)
printf 'f\ng\nh\n' >> "$repo/shop/total.sh"
run_git add -A && run_git commit -q -m change
head_sha=$(run_git rev-parse HEAD)
short_sha=$(run_git rev-parse --short "$head_sha")

# A round folder for base..head with a passing block for each topic select-topics.sh lists, a
# verification block and a SCOPE: block: the good case every other case edits.
build_round() {
  round="$work_dir/round-$RANDOM$RANDOM"
  mkdir -p "$round/verdicts"
  run_git diff --src-prefix=a/ --dst-prefix=b/ "$base" "$head_sha" > "$round/review.diff"
  run_git diff --name-only "$base" "$head_sha" > "$round/changed-files.txt"
  printf 'HEAD_SHA=%s\nBASE=%s\n' "$head_sha" "$base" > "$round/meta.env"
  local topic
  for topic in $(bash "$scripts/select-topics.sh" "$round/review.diff" "$round/changed-files.txt" "$repo" | sed -n 's/^TOPICS=//p' | tr ',' ' '); do
    printf 'TOPIC: %s\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@%s and found nothing to fix\nFINDINGS:\n- none\n' "$topic" "$short_sha" > "$round/verdicts/$topic.txt"
  done
  [ ! -f "$round/verdicts/simplicity.txt" ] || add_simplicity_units
  # The diff changes source, so the testing block carries the run its findings rest on.
  [ ! -f "$round/verdicts/testing.txt" ] || set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash tests/total.test.sh exit 0\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@$short_sha and found nothing to fix\nFINDINGS:\n- none\n"
  # shellcheck disable=SC2016 # the fence is part of a pasted block.
  printf 'SCOPE:\nBOXES:\n- [N/A] §G1: a local diff, no other PR\n- [PASS] §G2: matches the title\n- [N/A] §G3: no linked issue\n- [N/A] §G4: read the diff whole\n- [PASS] §G5: weighed one other script\n- [PASS] §G12: read whole at the head: %s\n' "$(tr '\n' ' ' < "$round/changed-files.txt")" > "$round/verdicts/scope.txt"
}

last_output=""
last_status=0
run_verify() {
  last_status=0
  last_output=$(bash "$verify" "$@" 2>&1) || last_status=$?
}
expect_clean() {
  run_verify "$round" "$repo"
  expect_eq "$1" 0 "$last_status"
}
expect_problem() {
  local label=$1 needle=$2
  shift 2
  run_verify "$@" "$round" "$repo"
  expect_eq "$label: exits 1" 1 "$last_status"
  expect_contains "$label: says" "$needle" "$last_output"
}
# Overwrites a topic's verdict file with the given text (\n escapes expanded).
# A simplicity block answers every unit of the diff (L5: skeptic-units.sh check-simplicity), so the fixtures that are not
# about that check get the answers added; write_own_simplicity_block writes one as an agent would, with none added.
simplicity_answers="simplest: the plain form, nothing shorter; one caller: no prop or branch for one caller, read the callers; built-in: searched the repo and its libraries, 0 hits"
add_simplicity_units() {
  local units_text="UNITS:"$'\n' unit
  while IFS= read -r unit; do
    [ -z "$unit" ] || units_text+="- $unit: $simplicity_answers"$'\n'
  done <<< "$(bash "$scripts/skeptic-units.sh" list "$round/review.diff" "$repo")"
  UNITS_TEXT="$units_text" awk '/^UNITS:$/ || /^- .*: simplest: / { next } { print } /^STATUS:/ { printf "%s", ENVIRON["UNITS_TEXT"] }' "$round/verdicts/simplicity.txt" > "$round/verdicts/simplicity.tmp"
  mv "$round/verdicts/simplicity.tmp" "$round/verdicts/simplicity.txt"
}
write_own_simplicity_block() { printf '%b' "$1" > "$round/verdicts/simplicity.txt"; }
set_topic() {
  printf '%b' "$2" > "$round/verdicts/$1.txt"
  if [ "$1" = simplicity ]; then add_simplicity_units; fi
}

build_round
expect_clean "a complete round passes"
expect_contains "it prints a verification block" "TOPIC: verification" "$last_output"
expect_contains "its status is PASS" "STATUS: PASS" "$last_output"
expect_contains "it counts the resolved citations" "1 citation(s) path:line@sha, every one resolves at head $short_sha" "$last_output"
expect_contains "it says what it did not judge" "SOURCE: verify-topic-blocks.sh" "$last_output"

# The tests line: a diff that changes source needs `tests: <command> exit 0` in the testing block.
set_topic testing "TOPIC: testing\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@$short_sha and found nothing to fix\nFINDINGS:\n- none\n"
expect_problem "no tests line" "no \"tests: <command> exit 0\" line"
expect_contains "it says to fix the test load first" "fix any test that fails to load first" "$last_output"
set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash tests/total.test.sh exit 1\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@$short_sha and found nothing to fix\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_eq "a failing tests line fails the round" 1 "$last_status"
expect_contains "it says to fix the test load first" "did not pass: fix the test load or the failing tests first" "$last_output"
set_topic testing "TOPIC: testing\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@$short_sha; tests: bash tests/total.test.sh exit 0\nFINDINGS:\n- none\n"
expect_clean "a tests line inside a box counts"
set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash a.sh exit 0\ntests: bash b.sh exit 2\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@$short_sha and found nothing to fix\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_eq "one failing run among passing ones fails the round" 1 "$last_status"
set_topic react "TOPIC: react\nSTATUS: PASS\ntests: bash a.sh exit 0\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@$short_sha and found nothing to fix\nFINDINGS:\n- none\n"
build_round
printf 'x\n' > "$round/changed-files.txt"
printf 'diff --git a/shop/total.test.sh b/shop/total.test.sh\n--- a/shop/total.test.sh\n+++ b/shop/total.test.sh\n@@ -1 +1,2 @@\n a\n+b\n' > "$round/review.diff"
printf 'shop/total.test.sh\n' > "$round/changed-files.txt"
rm -f "$round/verdicts/scope.txt"
set_topic testing "TOPIC: testing\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: read shop/total.sh:7@$short_sha and found nothing to fix\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_not_contains "a tests-only diff needs no tests line" "tests: <command>" "$last_output"
build_round

# --topics: the caller's own topic list replaces select-topics.sh's, so a fix review that graded two
# topics is not asked for the others.
set_topic clarity ""
rm -f "$round/verdicts/clarity.txt"
expect_problem "a listed topic with no block" "no TOPIC: clarity block"
run_verify --topics naming "$round" "$repo"
expect_eq "--topics naming: only naming is required" 0 "$last_status"
run_verify --topics naming,clarity "$round" "$repo"
expect_eq "--topics naming,clarity: a named topic with no block fails" 1 "$last_status"
expect_contains "--topics: says which" "no TOPIC: clarity block" "$last_output"
# --own-block: a topic reviewer checks its own block before it returns (§G11): the session's SCOPE: block is not asked for.
build_round
rm "$round/verdicts/scope.txt"
for other in "$round"/verdicts/*; do [ "$(basename "$other")" = naming.txt ] || rm "$other"; done
run_verify --topics naming "$round" "$repo"
expect_eq "§G11 a lone block with no SCOPE: fails without --own-block" 1 "$last_status"
expect_contains "§G11 and the problem is the missing SCOPE: block" "no SCOPE: block" "$last_output"
run_verify --own-block --topics naming "$round" "$repo"
expect_eq "§G11 --own-block checks the lone block with no SCOPE: and passes" 0 "$last_status"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1\nFINDINGS:\n- none\n"
run_verify --own-block --topics naming "$round" "$repo"
expect_eq "§G11 --own-block still fails a block with a box that has no evidence" 1 "$last_status"
# §G13 a passing round lifts its edit lock; a failing round and --own-block leave it.
build_round
printf 'repo=%s\n' "$repo" > "$round/review.lock"
rm "$round/verdicts/scope.txt"
run_verify "$round" "$repo"
expect_eq "§G13 a failing round keeps its lock" yes "$([ -f "$round/review.lock" ] && echo yes || echo no)"
build_round
printf 'repo=%s\n' "$repo" > "$round/review.lock"
run_verify --own-block --topics naming "$round" "$repo"
expect_eq "§G13 --own-block keeps the round's lock" yes "$([ -f "$round/review.lock" ] && echo yes || echo no)"
run_verify "$round" "$repo"
expect_eq "§G13 a passing round exits 0" 0 "$last_status"
expect_eq "§G13 a passing round lifts its lock" no "$([ -f "$round/review.lock" ] && echo yes || echo no)"
# L15: review-lock.sh start records the repo's content; a round that closes on other content (a script wrote past the
# edit guard) is void: the lock lifts, the files are listed, and the person hears of it before the work goes on.
build_round
bash "$scripts/review-lock.sh" start "$round" "$repo" > /dev/null
expect_eq "L15 the lock records the content the round opened on" yes "$(grep -Eq '^tree=[0-9a-f]{40}$' "$round/review.lock" && echo yes || echo no)"
run_verify "$round" "$repo"
expect_eq "L15 unchanged content: the round passes" 0 "$last_status"
build_round
bash "$scripts/review-lock.sh" start "$round" "$repo" > /dev/null
printf 'echo sneaky\n' > "$repo/shop/sneaky.sh"
run_verify "$round" "$repo"
expect_eq "L15 a file written during the round voids it" 1 "$last_status"
expect_contains "L15 the result says the round is void" "this round's result is void" "$last_output"
expect_contains "L15 it lists the file" "shop/sneaky.sh" "$last_output"
expect_contains "L15 it tells the agent to explain to the person" "Tell the person how each file changed" "$last_output"
expect_contains "L15 it says other routes are caught" "Don't work around this. Any other route is caught." "$last_output"
expect_eq "L15 a void round lifts its lock, so the new round can start" no "$([ -f "$round/review.lock" ] && echo yes || echo no)"
rm "$repo/shop/sneaky.sh"
build_round
bash "$scripts/review-lock.sh" start "$round" "$repo" > /dev/null
printf 'edited\n' >> "$repo/shop/total.sh"
run_verify "$round" "$repo"
expect_eq "L15 an edit to a tracked file voids the round too" 1 "$last_status"
run_git checkout -q -- shop/total.sh
build_round
bash "$scripts/review-lock.sh" start "$round" "$repo" > /dev/null
mkdir -p "$repo/plugins/p/.claude-plugin"
printf '{"version": "1.0.1"}\n' > "$repo/plugins/p/.claude-plugin/plugin.json"
run_verify "$round" "$repo"
expect_eq "L15 the commit step's version bump does not void a round" 0 "$last_status"
rm -r "$repo/plugins"
# --own-block compares nothing: only the round's close does.
build_round
bash "$scripts/review-lock.sh" start "$round" "$repo" > /dev/null
printf 'echo sneaky\n' > "$repo/shop/sneaky.sh"
run_verify --own-block --topics naming "$round" "$repo"
expect_eq "L15 --own-block does not run the content check" 0 "$last_status"
rm "$repo/shop/sneaky.sh"

# L3: --own-block --stdin reads the reviewer's blocks from stdin, so nothing is written while the round is locked.
build_round
rm "$round/verdicts/scope.txt"
for other in "$round"/verdicts/*; do [ "$(basename "$other")" = naming.txt ] || rm "$other"; done
cp "$round/verdicts/naming.txt" "$work_dir/naming-block.txt"
rm -r "$round/verdicts"
bash "$scripts/review-lock.sh" start "$round" "$repo" > /dev/null
round_listing=$(cd "$round" && find . | sort)
last_status=0
last_output=$(bash "$verify" --own-block --stdin --topics naming "$round" "$repo" < "$work_dir/naming-block.txt" 2>&1) || last_status=$?
expect_eq "L3 a block piped on stdin passes with the lock on and no verdicts folder" 0 "$last_status"
expect_eq "L3 the round folder is not written" "$round_listing" "$(cd "$round" && find . | sort)"
expect_eq "L3 the round's lock stays" yes "$([ -f "$round/review.lock" ] && echo yes || echo no)"
last_status=0
last_output=$(printf 'TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1\nFINDINGS:\n- none\n' | bash "$verify" --own-block --stdin --topics naming "$round" "$repo" 2>&1) || last_status=$?
expect_eq "L3 a block on stdin with a box that has no evidence fails" 1 "$last_status"
last_status=0
last_output=$(printf 'no block here\n' | bash "$verify" --own-block --stdin --topics naming "$round" "$repo" 2>&1) || last_status=$?
expect_eq "L3 stdin with no TOPIC: block fails" 1 "$last_status"
expect_contains "L3 and says no verdict blocks" "no verdict blocks" "$last_output"
last_status=0
bash "$verify" --stdin --topics naming "$round" "$repo" < "$work_dir/naming-block.txt" > /dev/null 2>&1 || last_status=$?
expect_eq "L3 --stdin without --own-block is a usage error" 2 "$last_status"

build_round
expect_clean "a complete round passes again"
# A sandboxed shell denied the system temp folder: the scratch folder is made beside review.diff.
# shellcheck source=../../kc-handbook/tests/lib/denied-system-temp.sh
. "$tests_dir/../../kc-handbook/tests/lib/denied-system-temp.sh"
denied_temp_bin=$(kc_make_denied_temp_bin "$work_dir")
denied_status=0
PATH="$denied_temp_bin:$PATH" bash "$verify" "$round" "$repo" >/dev/null 2>&1 || denied_status=$?
expect_eq "the system temp folder denied: a complete round still passes" 0 "$denied_status"

# The passing block is the verification record: it is not read back as a topic block, and the
# receipt's shape check (TOPIC:, STATUS:, a box with evidence) accepts it.
printf '%s\n' "$last_output" > "$round/verdicts/verification.txt"
expect_clean "its own earlier output in verdicts/ is not read back"

# --- citations ---------------------------------------------------------------
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:7@1234567\nFINDINGS:\n- none\n"
expect_problem "§V12: a citation with another sha" "sha 1234567 is not the head $short_sha" 
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read total.sh:7@$short_sha\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_eq "§V12: a bare file name: exits 1" 1 "$last_status"
expect_problem "a bare file name is told where the file is" "total.sh does not exist at the head" 
expect_contains "the hint names the repo path" "(cite the repo path: shop/total.sh)" "$last_output"
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:99@$short_sha\nFINDINGS:\n- none\n"
expect_problem "§V12: a line past the end of the file" "line 99 is not in shop/total.sh at the head (it has 8)"

# --- sweeps ------------------------------------------------------------------
build_round
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 3 hits: shop/total.sh:6 ok, shop/total.sh:7 ok\nFINDINGS:\n- none\n"
expect_problem "3 hits with 2 verdicts" "§C1: \"grepped widgets: 3 hits\" has 2 per-hit verdict(s)"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 3 hits: shop/total.sh:6 ok, shop/total.sh:7 ok, shop/total.sh:8 ok\nFINDINGS:\n- none\n"
expect_clean "3 hits with 3 verdicts passes"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 3 hits\n    shop/total.sh:6 ok\n    shop/total.sh:7 ok\n    shop/total.sh:8 ok\nFINDINGS:\n- none\n"
expect_clean "per-hit verdicts on indented lines under the box count"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 0 hits\nFINDINGS:\n- none\n"
expect_clean "0 hits needs no verdicts"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 1 hit: shop/total.sh:6 ok; grepped gadgets: 2 hits: shop/total.sh:7 ok\nFINDINGS:\n- none\n"
expect_problem "each sweep in a box is counted on its own" "\"grepped gadgets: 2 hits\" has 1 per-hit verdict(s)"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 3 hits: shared/reproduce-commands:2 ok, bin/setup:4 ok, shop/Makefile:L1 ok\nFINDINGS:\n- none\n"
expect_clean "per-hit verdicts citing extensionless files with a directory count"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 2 hits: hits:3 ok, count:4 ok\nFINDINGS:\n- none\n"
expect_problem "a plain word and a number is not a citation" "has 0 per-hit verdict(s)"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 2 hits: shop/total.sh:6 ok, shop/total.sh:6 ok\nFINDINGS:\n- none\n"
expect_problem "one location twice is one verdict" "has 1 per-hit verdict(s)"

# --- boxes that contradict themselves ----------------------------------------
build_round
set_topic naming "TOPIC: naming\nSTATUS: FAIL\nBOXES:\n- [FAIL] §N1: PASS, every name reads as its role\nFINDINGS:\n- none\n"
expect_problem "a FAIL box whose text says PASS" "§N1 is marked FAIL but its text says PASS"
set_topic naming "TOPIC: naming\nSTATUS: FAIL\nBOXES:\n- [FAIL] §N1: N/A, no new names\nFINDINGS:\n- none\n"
expect_problem "a FAIL box whose text says N/A" "§N1 is marked FAIL but its text says N/A"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: FAIL, a name hides its role\nFINDINGS:\n- none\n"
expect_problem "a PASS box whose text says FAIL" "§N1 is marked PASS but its text says FAIL"
set_topic naming "TOPIC: naming\nSTATUS: FAIL\nBOXES:\n- [FAIL] §N1: shop/total.sh:6 a name is unclear, but PASS elsewhere\nFINDINGS:\n- none\n"
expect_clean "PASS in the middle of a FAIL box's text is not a contradiction"

# --- STATUS against boxes ----------------------------------------------------
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [FAIL] §N1: shop/total.sh:7 unclear\n- [PASS] §N2: fine\nFINDINGS:\n- x\n"
expect_problem "STATUS: PASS with a FAIL box" "TOPIC: naming says STATUS: PASS but 1 box(es) are FAIL (§N1)"
set_topic naming "TOPIC: naming\nSTATUS: FAIL\nBOXES:\n- [PASS] §N1: fine\nFINDINGS:\n- none\n"
expect_problem "STATUS: FAIL with no FAIL box" "TOPIC: naming says STATUS: FAIL but no box is FAIL"
set_topic naming "TOPIC: naming\nSTATUS: PASS (N/A)\nBOXES:\n- [PASS] §N1: fine\nFINDINGS:\n- none\n"
expect_problem "STATUS: PASS (N/A) with a PASS box" "TOPIC: naming says STATUS: PASS (N/A) but a box is not N/A"
set_topic naming "TOPIC: naming\nSTATUS: PASS (N/A)\nBOXES:\n- [N/A] §N1: no names added\nFINDINGS:\n- none\n"
expect_clean "STATUS: PASS (N/A) with only N/A boxes passes"
set_topic naming "TOPIC: naming\nBOXES:\n- [PASS] §N1: fine\nFINDINGS:\n- none\n"
expect_problem "no STATUS line" "TOPIC: naming has no STATUS: line"

# --- topic blocks and SCOPE ---------------------------------------------------
build_round
rm "$round/verdicts/testing.txt"
expect_problem "a listed topic with no block" "verdicts/: no TOPIC: testing block"
build_round
rm "$round/verdicts/scope.txt"
expect_problem "no SCOPE block" "verdicts/: no SCOPE: block"
build_round
sed '/§G3/d' "$round/verdicts/scope.txt" > "$work_dir/scope.tmp" && mv "$work_dir/scope.tmp" "$round/verdicts/scope.txt"
expect_problem "a SCOPE block without §G3" "SCOPE: marks §G3 0 time(s)"
build_round
printf -- '- [PASS] §G2: again\n' >> "$round/verdicts/scope.txt"
expect_problem "§G2 marked twice" "SCOPE: marks §G2 2 time(s)"
build_round
sed '/§G12/d' "$round/verdicts/scope.txt" > "$work_dir/scope.tmp" && mv "$work_dir/scope.tmp" "$round/verdicts/scope.txt"
expect_problem "§G12: a SCOPE block with no whole-file read line" "SCOPE: has no §G12 line"
build_round
first_changed=$(head -n 1 "$round/changed-files.txt")
sed "/§G12/s#$first_changed##" "$round/verdicts/scope.txt" > "$work_dir/scope.tmp" && mv "$work_dir/scope.tmp" "$round/verdicts/scope.txt"
expect_problem "§G12: a changed file the read line leaves out" "§G12 does not name $first_changed"
build_round
awk -v moved="$first_changed" '/§G12:/ { sub(moved, ""); print; print "  " moved " (wrapped onto its own line)"; next } { print }' "$round/verdicts/scope.txt" > "$work_dir/scope.tmp" && mv "$work_dir/scope.tmp" "$round/verdicts/scope.txt"
expect_clean "§G12: a file named on the read line's wrapped continuation counts"
build_round
sed 's/^- \[PASS\] §G12:/- [N\/A] §G12:/' "$round/verdicts/scope.txt" > "$work_dir/scope.tmp" && mv "$work_dir/scope.tmp" "$round/verdicts/scope.txt"
expect_problem "§G12: an N/A whole-file read line is refused" "SCOPE: has no §G12 line"
build_round
# shellcheck disable=SC2016 # the fence is part of a pasted block.
printf '```\nTOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: every name reads as its role\nFINDINGS:\n- none\n```\n' > "$round/verdicts/naming.txt"
expect_clean "a block pasted inside a code fence is read"

# One run lists every problem, not the first.
build_round
rm "$round/verdicts/testing.txt" "$round/verdicts/scope.txt"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [FAIL] §N1: PASS\nFINDINGS:\n- none\n"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: grepped widgets: 4 hits: shop/total.sh:6@abcdef0\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_eq "several problems: one line each" 7 "$(printf '%s\n' "$last_output" | grep -c .)"
expect_contains "several problems: the missing topic" "no TOPIC: testing block" "$last_output"
expect_contains "several problems: the missing scope" "no SCOPE: block" "$last_output"
expect_contains "several problems: the contradiction and the status" "says STATUS: PASS but 1 box(es) are FAIL" "$last_output"
expect_contains "several problems: the sweep" "has 1 per-hit verdict(s)" "$last_output"
expect_contains "several problems: the citation" "sha abcdef0 is not the head" "$last_output"

# --- layout asserted by reasoning ---------------------------------------------
build_round
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: layout fine at 1920, estimated by calculation: 20cqw leaves 384px\nFINDINGS:\n- none\n"
expect_problem "a layout box passed by calculation" "§R19 states behaviour it did not run or measure (\"estimated\")"
expect_contains "it tells the topic to run or measure it" "run or measure it" "$last_output"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: the card should render without overflow on narrow screens\nFINDINGS:\n- none\n"
expect_problem "a layout box that says should render" "states behaviour it did not run or measure"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: estimated column width 41px at 375\nFINDINGS:\n- none\n"
expect_problem "an estimated width" "states behaviour it did not run or measure (\"estimated\")"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: it would fit, see captures/wide-1920.png\nFINDINGS:\n- none\n"
expect_clean "reasoning words beside a screenshot path pass"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: should render fine; measured 412px wide at 1920\nFINDINGS:\n- none\n"
expect_clean "reasoning words beside a measured value pass"
set_topic react "TOPIC: react\nSTATUS: FAIL\nBOXES:\n- [FAIL] §R19: estimated width is wrong, would overflow\nFINDINGS:\n- x\n"
expect_clean "a FAIL box is not held to it"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R1: estimated delivery date is shown by the order page\nFINDINGS:\n- none\n"
expect_clean "estimated with no layout word is not a layout claim"
set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash t.sh exit 0\nBOXES:\n- [PASS] §T1: the empty state will display a notice; read shop/total.sh:7@$short_sha\nFINDINGS:\n- none\n"
expect_problem "any topic's box that says what will display, with nothing run" "(\"will display\")"
set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash t.sh exit 0\nBOXES:\n- [PASS] §T1: the page should load in 40ms; 12 passed\nFINDINGS:\n- none\n"
expect_clean "a behaviour claim beside a passed-test count passes"
set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash t.sh exit 0\nBOXES:\n- [PASS] §T1: the page should load; exit 0\nFINDINGS:\n- none\n"
expect_clean "a behaviour claim beside exit 0 passes"
set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash t.sh exit 0\nBOXES:\n- [PASS] §T1: the page would load quickly; GET /cart 200\nFINDINGS:\n- none\n"
expect_clean "a behaviour claim beside a request line passes"
set_topic testing "TOPIC: testing\nSTATUS: PASS\ntests: bash t.sh exit 0\nBOXES:\n- [PASS] §T1: the response time is estimated at 40ms from the query count\nFINDINGS:\n- none\n"
expect_problem "an estimated response time is behaviour not measured" "(\"estimated\")"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: column width computed by hand is 41px\nFINDINGS:\n- none\n"
expect_problem "a layout box computed by hand" "(\"computed by hand\")"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: the header wouldn't overflow on paper\nFINDINGS:\n- none\n"
expect_problem "a layout box that holds on paper" "states behaviour it did not run or measure"
set_topic react "TOPIC: react\nSTATUS: PASS\nBOXES:\n- [PASS] §R19: in theory the sidebar column stays visible on a narrow screen\nFINDINGS:\n- none\n"
expect_problem "a layout box that holds in theory" "(\"in theory\")"

# --- dense expressions (clarity §C13) -----------------------------------------
# The round's diff is replaced by one adding two dense lines (a call chain, calls nested three deep)
# and a plain one; the topics listed stay the ones the original diff picked.
build_dense_round() {
  build_round
  printf 'diff --git a/shop/total.sh b/shop/total.sh\n--- a/shop/total.sh\n+++ b/shop/total.sh\n@@ -5,0 +6,3 @@\n+names=items.filter(isPaid).map(toName).join(",")\n+price=formatMoney(roundCents(convert(amount, rate)))\n+total=sum(items)\n' > "$round/review.diff"
  # The three lines are shell assignments, so the naming topic's bare-word sweep has its own receipt.
  set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N5: grepped bare-word declarations: 3 hits: shop/total.sh:6 ok, shop/total.sh:7 ok, shop/total.sh:8 ok\nFINDINGS:\n- none\n"
}
set_dense_clarity_topic() { set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C13: $1\nFINDINGS:\n- none\n"; }
build_dense_round
set_dense_clarity_topic "grepped dense expressions: 2 hits: shop/total.sh:6 chain kept, shop/total.sh:7 nested kept"
expect_clean "dense expressions: a verdict for each hit passes"
set_dense_clarity_topic "grepped dense expressions: 2 hits: shop/total.sh:L6 chain kept, shop/total.sh:L7 nested kept"
expect_clean "dense expressions: an L-prefixed line number counts"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C13: no dense expression\nFINDINGS:\n- none\n"
expect_problem "dense expressions: hits in the diff and no receipt" "dense-expressions.sh finds 2 hit(s) in review.diff but no \"grepped dense expressions: 2 hits\" receipt"
set_dense_clarity_topic "grepped dense expressions: 0 hits"
expect_problem "dense expressions: a receipt that says 0 when the script finds 2" "\"grepped dense expressions: 0 hits\" but dense-expressions.sh finds 2 in review.diff"
set_dense_clarity_topic "grepped dense expressions: 1 hit: shop/total.sh:6 chain kept"
expect_problem "dense expressions: a receipt that counts one of two" "but dense-expressions.sh finds 2 in review.diff"
set_dense_clarity_topic "grepped dense expressions: 3 hits: shop/total.sh:6 a, shop/total.sh:7 b, shop/total.sh:8 c"
expect_problem "dense expressions: a receipt that counts the plain line too" "but dense-expressions.sh finds 2 in review.diff"
set_dense_clarity_topic "grepped dense expressions: 2 hits: shop/total.sh:6 chain kept, shop/total.sh:8 plain"
expect_problem "dense expressions: two verdicts, one on a line that is not a hit" "dense expressions hit shop/total.sh:7 has no verdict of its own"
set_dense_clarity_topic "grepped dense expressions: 2 hits: shop/total.sh:6 chain kept, shop/total.sh:70 other"
expect_problem "dense expressions: line 70 is not line 7" "dense expressions hit shop/total.sh:7 has no verdict of its own"
# A path with regex characters is matched as written, and only as a whole token.
build_round
printf 'diff --git a/app/(portal)/page.ts b/app/(portal)/page.ts\n--- a/app/(portal)/page.ts\n+++ b/app/(portal)/page.ts\n@@ -0,0 +1,1 @@\n+const names = items.filter(isPaid).map(toName).join(",")\n' > "$round/review.diff"
add_simplicity_units
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N5: grepped bare-word declarations: 1 hit: app/(portal)/page.ts:1 ok\nFINDINGS:\n- none\n"
set_dense_clarity_topic "grepped dense expressions: 1 hit: app/(portal)/page.ts:1 chain kept"
expect_clean "dense expressions: a path with parentheses is matched as written"
set_dense_clarity_topic "grepped dense expressions: 1 hit: lib/app/(portal)/page.ts:1 chain kept"
expect_problem "dense expressions: another file's path ending in the hit's path is not the hit" "dense expressions hit app/(portal)/page.ts:1 has no verdict of its own"

build_dense_round
set_dense_clarity_topic "grepped dense expressions: 2 hits: lib/shop/total.sh:6 first, then shop/total.sh:6 chain kept, shop/total.sh:7 nested kept"
expect_clean "dense expressions: a text whose first candidate fails the whole-token check still finds a later one"

# A kc-handbook without the sweep (an older install) is not held to the receipt.
old_install="$work_dir/old-install"
mkdir -p "$old_install"
cp -R "$(dirname "$scripts")" "$old_install/kc-reviewer"
cp -R "$(dirname "$scripts")/../kc-handbook" "$old_install/kc-handbook"
rm "$old_install/kc-handbook/skills/clarity/scripts/dense-expressions.sh"
build_dense_round
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C13: no dense expression\nFINDINGS:\n- none\n"
last_status=0
last_output=$(bash "$old_install/kc-reviewer/scripts/verify-topic-blocks.sh" "$round" "$repo" 2>&1) || last_status=$?
expect_eq "dense expressions: an install without the sweep passes a round with hits and no receipt" 0 "$last_status"

build_round
set_dense_clarity_topic "grepped dense expressions: 0 hits"
expect_clean "dense expressions: 0 hits and a diff with none passes"
set_dense_clarity_topic "grepped dense expressions: 1 hit: shop/total.sh:7 chain kept"
expect_problem "dense expressions: a hit counted where the script finds none" "but dense-expressions.sh finds 0 in review.diff"
build_round
expect_clean "dense expressions: no receipt and no hit passes"

# --- a sweep line that names a per-hit field needs it in each hit's verdict (§SEC1 conditions:) ----------
build_round
printf 'diff --git a/shop/refund.ts b/shop/refund.ts\n--- a/shop/refund.ts\n+++ b/shop/refund.ts\n@@ -0,0 +1,2 @@\n+const orderId = req.params.orderId\n+const reason = req.body.reason\n' > "$round/review.diff"
set_topic security "TOPIC: security\nSTATUS: PASS\nBOXES:\n- [PASS] §SEC9: grepped request surface: 2 hits: shop/refund.ts:1 order id checked against the caller; shop/refund.ts:2 free text, stored escaped\nFINDINGS:\n- none\n"
run_verify --topics security "$round" "$repo"
expect_contains "conditions: a request hit with no conditions list is refused" "request surface hit shop/refund.ts:1 has no conditions: in its verdict (security §SEC9)" "$last_output"
expect_contains "conditions: each hit is held on its own" "request surface hit shop/refund.ts:2 has no conditions: in its verdict" "$last_output"
set_topic security "TOPIC: security\nSTATUS: PASS\nBOXES:\n- [PASS] §SEC9: grepped request surface: 2 hits: shop/refund.ts:1 conditions: signed in (auth middleware), order owner (RefundPolicy#create), order not archived (Refund.create guard); shop/refund.ts:2 free text, stored escaped\nFINDINGS:\n- none\n"
run_verify --topics security "$round" "$repo"
expect_not_contains "conditions: a hit with its conditions passes" "shop/refund.ts:1 has no conditions:" "$last_output"
expect_contains "conditions: a conditions list on one hit does not cover the next" "shop/refund.ts:2 has no conditions: in its verdict" "$last_output"
set_topic security "TOPIC: security\nSTATUS: PASS\nBOXES:\n- [PASS] §SEC9: grepped request surface: 2 hits: shop/refund.ts:1 conditions: signed in (auth middleware), order owner (RefundPolicy#create); shop/refund.ts:2 conditions: same action as line 1, same conditions\nFINDINGS:\n- none\n"
run_verify --topics security "$round" "$repo"
expect_not_contains "conditions: every hit with its conditions passes" "has no conditions:" "$last_output"
set_topic security "TOPIC: security\nSTATUS: PASS\nBOXES:\n- [PASS] §SEC9: grepped request surface: 2 hits: shop/refund.ts:12 conditions: signed in (auth middleware) on a line outside the diff; shop/refund.ts:1 free text, stored escaped; shop/refund.ts:2 conditions: signed in (auth middleware), order owner (RefundPolicy#create)\nFINDINGS:\n- none\n"
run_verify --topics security "$round" "$repo"
expect_contains "conditions: a longer location that starts with the hit's does not lend it its conditions" "shop/refund.ts:1 has no conditions: in its verdict" "$last_output"
build_round

# --- every sweep a graded topic lists is run again --------------------------------
# A box that says "none" while the topic's own sweep finds a hit is how a skipped search passes.
build_ternary_round() {
  build_round
  printf 'diff --git a/shop/label.ts b/shop/label.ts\n--- a/shop/label.ts\n+++ b/shop/label.ts\n@@ -0,0 +1,1 @@\n+export const label = isPaid ? "Paid" : "Due"\n' > "$round/review.diff"
}
build_ternary_round
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C15: no ternary in the diff\nFINDINGS:\n- none\n"
expect_problem "sweeps: a graded topic's sweep with hits and no receipt" "ternaries.sh finds 1 hit(s) in review.diff but no \"grepped ternaries: 1 hits\" receipt"
expect_contains "sweeps: the message names the topic and box" "(clarity §C15)" "$last_output"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C15: grepped ternaries: 0 hits\nFINDINGS:\n- none\n"
expect_problem "sweeps: a receipt that says 0 when the sweep finds 1" "\"grepped ternaries: 0 hits\" but ternaries.sh finds 1 in review.diff"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C15: grepped ternaries: 1 hit: shop/label.ts:1 two plain strings, kept\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_not_contains "sweeps: a counted receipt with its verdict passes the sweep" "ternaries" "$last_output"
build_ternary_round
set_topic simplicity "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: checked near copies: 0 hits\nFINDINGS:\n- none\n"
run_verify --topics simplicity "$round" "$repo"
expect_not_contains "sweeps: a topic not graded this round is not held to its sweeps" "ternaries" "$last_output"

# AF: a PASS box resting only on "matches an existing pattern" fails; one that also says what was checked passes.
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: matches the existing pattern in shop/total.sh:7@$short_sha\nFINDINGS:\n- none\n"
expect_problem "AF: a PASS box whose only evidence is the existing pattern" "§X1 passes on \"matches an existing pattern\" alone"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: existing pattern\nFINDINGS:\n- none\n"
expect_problem "AF: a PASS box saying only existing pattern" "passes on \"matches an existing pattern\" alone"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: read every name in shop/total.sh:7@$short_sha, each says its role; matches the existing pattern\nFINDINGS:\n- none\n"
expect_clean "AF: a PASS box with its own evidence beside the existing pattern passes"

# AH: two topic blocks from one reviewer dispatch fail; distinct ids, and a stamped scope block, pass.
build_round
for stamped_topic in naming clarity; do
  { printf 'REVIEWER: reviewer-1\n'; cat "$round/verdicts/$stamped_topic.txt"; } > "$work_dir/stamped" && mv "$work_dir/stamped" "$round/verdicts/$stamped_topic.txt"
done
expect_problem "AH: two topic verdict files with the same REVIEWER: id" "clarity.txt, naming.txt carry the same REVIEWER: reviewer-1"
sed -i.bak 's/^REVIEWER: reviewer-1$/REVIEWER: reviewer-2/' "$round/verdicts/clarity.txt" && rm -f "$round/verdicts/clarity.txt.bak"
{ printf 'REVIEWER: reviewer-1\n'; cat "$round/verdicts/scope.txt"; } > "$work_dir/stamped" && mv "$work_dir/stamped" "$round/verdicts/scope.txt"
expect_clean "AH: one REVIEWER: id per topic block passes, a scope block is not a topic block"

# An agent's verification block is read like any topic's.
build_round
set_topic verification "TOPIC: verification\nSTATUS: PASS\nBOXES:\n- [FAIL] §V3: PASS\nFINDINGS:\n- none\n"
expect_problem "an agent's verification block with a contradiction" "§V3 is marked FAIL but its text says PASS"

# --- a later round -----------------------------------------------------------
# The delta renames one line, so only naming is listed; the receipt lines are needed, no Walk: line (AG).
printf 'f\ng\nh2\n' > "$repo/shop/total.sh"
run_git add -A && run_git commit -q -m rename
later_head=$(run_git rev-parse HEAD)
build_later() {
  round="$work_dir/later-$RANDOM$RANDOM"
  mkdir -p "$round/verdicts"
  printf 'diff --git a/shop/total.sh b/shop/total.sh\n--- a/shop/total.sh\n+++ b/shop/total.sh\n@@ -6,3 +6,3 @@\n f\n g\n-h\n+h2\n' > "$round/review.diff"
  printf 'shop/total.sh\n' > "$round/changed-files.txt"
  printf 'HEAD_SHA=%s\nBASE=%s\n' "$later_head" "$head_sha" > "$round/meta.env"
  printf 'TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:3@%s and every name reads true\nFINDINGS:\n- none\n' "$(run_git rev-parse --short "$later_head")" > "$round/verdicts/naming.txt"
  printf '2 fixes re-checked\n0 rewrites checked\n1 rename-only lines kept\n' > "$round/verdicts/checklist.txt"
}
build_later
run_verify --later-round "$round" "$repo"
expect_eq "a later round with its lines passes (only naming is listed)" 0 "$last_status"
expect_contains "it records the rename-only count" "1 rename-only lines kept" "$last_output"
expect_not_contains "it asks for no SCOPE block" "SCOPE" "$(printf '%s\n' "$last_output" | sed -n '1,/^FINDINGS/p')"
rm "$round/verdicts/checklist.txt"
expect_problem "a later round with no receipt lines" "no \"<n> fixes re-checked\" line" --later-round
expect_contains "it also asks for rewrites" "no \"<n> rewrites checked\" line" "$last_output"
expect_contains "and rename-only lines" "no \"<n> rename-only lines kept\" line" "$last_output"
expect_not_contains "AG: no Walk: line is asked of a later round" "Walk:" "$last_output"
build_later
printf '2 fixes re-checked\n0 rewrites checked\n3 rename-only lines kept\n' > "$round/verdicts/checklist.txt"
expect_problem "a rename-only count that is not the script's" "\"3 rename-only lines kept\" but rename-only-lines.sh lists 1" --later-round
build_later
expect_problem "round 1's rules on a later round's folder (no flag) ask for a SCOPE block" "no SCOPE: block"

# --- a byte the locale can't read (UTF-8 session, Latin-1 byte in a verdict) --------------------
build_dense_round
set_dense_clarity_topic "grepped dense expressions: 2 hits: shop/total.sh:6 caf\351 chain kept, shop/total.sh:7 nested kept"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N\351: read shop/total.sh:7@$short_sha, a caf\351 name and an emoji \360\237\231\202 found\n- [PASS] §N5: grepped bare-word declarations: 3 hits: shop/total.sh:6 ok, shop/total.sh:7 ok, shop/total.sh:8 ok\nFINDINGS:\n- none\n"
last_status=0
last_output=$(LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 bash "$verify" "$round" "$repo" 2>&1) || last_status=$?
expect_eq "multibyte: a verdict with a byte the locale cannot read is graded" 0 "$last_status"
expect_not_contains "multibyte: no awk conversion error" "multibyte" "$last_output"
expect_not_contains "multibyte: no illegal byte error" "illegal" "$last_output"

# --- usage -------------------------------------------------------------------
run_verify
expect_eq "usage: no arguments exits 2" 2 "$last_status"
run_verify "$work_dir/none" "$repo"
expect_eq "usage: a missing round folder exits 2" 2 "$last_status"

# --- every box of a topic's checklist (§V13) ---------------------------------------
checklists="$work_dir/checklists"
mkdir -p "$checklists/naming"
printf '## Review checklist\n\n- [ ] §N1 Names state the role.\n- [ ] §N2 Booleans are named.\n' > "$checklists/naming/SKILL.md"
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read every added name, each states its role\nFINDINGS:\n- none\n"
KC_TOPIC_CHECKLIST_ROOT=$checklists expect_problem "a topic that skips a box of its checklist" "TOPIC: naming has no verdict for N2: grade every box of its checklist"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read every added name, each states its role\n- [N/A] §N2: no boolean added in the diff\nFINDINGS:\n- none\n"
KC_TOPIC_CHECKLIST_ROOT=$checklists run_verify "$round" "$repo"
expect_eq "every box graded passes" 0 "$last_status"
expect_contains "it counts the checklist boxes" "§V13: every box of each topic's checklist has a verdict with evidence (2 checklist box(es))" "$last_output"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: fine\n- [N/A] §N2: no boolean added in the diff\nFINDINGS:\n- none\n"
KC_TOPIC_CHECKLIST_ROOT=$checklists expect_problem "a box with no evidence" "naming: §N1 has no evidence: say what was checked and what was found"
# A topic whose skill has no box stops with a reason, not silently under set -e.
empty_checklists="$work_dir/empty-checklists"
mkdir -p "$empty_checklists/naming"
printf '## Review checklist\n\nNothing to tick yet.\n' > "$empty_checklists/naming/SKILL.md"
build_round
KC_TOPIC_CHECKLIST_ROOT=$empty_checklists expect_problem "a graded topic whose checklist has no box is named" "TOPIC: naming was graded, but its checklist has no box"

# project-conventions grades the repo's own review conventions at the head.
mkdir -p "$repo/.claude"
# Earlier cases left shop/total.sh shorter; the round's blocks cite its line 7.
printf 'a\nb\nc\nd\ne\nf\ng\nh\n' > "$repo/shop/total.sh"
printf '## Checklist\n\n- [ ] R1: settings read from the environment first.\n' > "$repo/.claude/review-conventions.md"
run_git add -A && run_git commit -q -m conventions
head_sha=$(run_git rev-parse HEAD)
short_sha=$(run_git rev-parse --short "$head_sha")
build_round
printf 'TOPIC: project-conventions\nSTATUS: PASS (N/A)\nBOXES:\n- [N/A] none: nothing to grade here\nFINDINGS:\n- none\n' > "$round/verdicts/project-conventions.txt"
expect_problem "project-conventions skips a rule of the repo" "TOPIC: project-conventions has no verdict for R1"
printf 'TOPIC: project-conventions\nSTATUS: PASS (N/A)\nBOXES:\n- [N/A] R1: the diff reads no setting\nFINDINGS:\n- none\n' > "$round/verdicts/project-conventions.txt"
expect_clean "project-conventions grading each rule passes"

# --- a working-tree round (MODE=worktree) ------------------------------------------
# The review read uncommitted content: a file HEAD does not have yet. Its citation carries the head's
# sha and resolves in the round's TREE, so the round passes; without the TREE line it is a usage error.
build_round
printf 'TOPIC: project-conventions\nSTATUS: PASS (N/A)\nBOXES:\n- [N/A] R1: the diff reads no setting\nFINDINGS:\n- none\n' > "$round/verdicts/project-conventions.txt"
printf 'refund\nreturn\nrestock\n' > "$repo/shop/refund.sh"
round_tree=$(cd "$repo" && bash "$scripts/tree-hash.sh")
rm "$repo/shop/refund.sh"
printf 'MODE=worktree\nTREE=%s\n' "$round_tree" >> "$round/meta.env"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §X1: read shop/refund.sh:3@$short_sha and found nothing to fix\nFINDINGS:\n- none\n"
expect_clean "§V12: a worktree round's citation of an uncommitted file resolves in its TREE"
sed -i.bak '/^TREE=/d' "$round/meta.env"
run_verify "$round" "$repo"
expect_eq "a worktree round with no TREE is a usage error" 2 "$last_status"
expect_contains "it says the TREE is missing" "has MODE=worktree and names no TREE" "$last_output"

# --- a verdict's claim about a line must hold at the base ref (§V14) --------------------------------
# shop/total.sh lines 1-5 are at the base; the diff adds lines 6-8. The repo's review conventions come out first,
# so these rounds need no project-conventions block.
run_git rm -q .claude/review-conventions.md && run_git commit -q -m "drop conventions"
head_sha=$(run_git rev-parse HEAD)
short_sha=$(run_git rev-parse --short "$head_sha")
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: unchanged: shop/total.sh:2, read the surrounding names\nFINDINGS:\n- none\n"
expect_clean "§V14: a line the base has, tagged unchanged, passes"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [N/A] §N1: matches main: shop/total.sh:3, so no new names\nFINDINGS:\n- none\n"
expect_clean "§V14: a line the base has, called matching main, passes"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: pre-existing: shop/total.sh:7, so no new names\nFINDINGS:\n- none\n"
expect_problem "§V14: a line the diff adds, tagged pre-existing" "cites shop/total.sh:7 as \"pre-existing\", but review.diff adds that line"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: moved: shop/total.sh:8, from the old helper, nothing new\nFINDINGS:\n- none\n"
expect_problem "§V14: a line the diff adds, called moved" "as \"moved\", but review.diff adds that line: a line the diff adds or moves is new code"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: the file was removed and re-added, shop/total.sh:8 read\nFINDINGS:\n- none\n"
expect_clean "§V14: removed is not moved"
set_topic naming "TOPIC: naming\nSTATUS: FAIL\nBOXES:\n- [FAIL] §N1: shop/total.sh:6 a name moved without its docs\nFINDINGS:\n- shop/total.sh:6 name moved without its docs\n"
expect_clean "§V14: a FAIL box and its finding may say moved"
set_topic naming "TOPIC: naming\nSTATUS: FAIL\nBOXES:\n- [FAIL] §N1: shop/total.sh:6 a name is unclear\nFINDINGS:\n- pre-existing: shop/total.sh:6 a name problem\n"
expect_problem "§V14: a finding tagging an added line pre-existing" "cites shop/total.sh:6 as \"pre-existing\", but review.diff adds that line"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: unchanged: shop/total.sh:2; shop/total.sh:7 is the new copy, read in full\nFINDINGS:\n- none\n"
expect_clean "§V14: a tag checks its own location, not another cited beside it"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: unchanged: shop/total.sh:99, read the surrounding names\nFINDINGS:\n- none\n"
expect_problem "§V14: a line past the end of the file, tagged unchanged" "shop/total.sh:99 as \"unchanged\", but the file has no such line"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: shop/total.sh:7 is pre-existing, so no new names\nFINDINGS:\n- none\n"
expect_problem "§V14: pre-existing with no tag" "naming says pre-existing 1 times but tags 0"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: shop/total.sh:6 a name is unclear. This is pre-existing.\nFINDINGS:\n- none\n"
expect_problem "§V14: pre-existing in the next sentence with no tag" "naming says pre-existing 1 times but tags 0"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: pre-existing: shop/total.sh:2, shop/total.sh:7 are both old\nFINDINGS:\n- none\n"
expect_problem "§V14: every location in a comma list is checked" "cites shop/total.sh:7 as \"pre-existing\", but review.diff adds that line"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: pre-existing: shop/total.sh:2-7 are old\nFINDINGS:\n- none\n"
expect_problem "§V14: every line of a range is checked" "cites shop/total.sh:6 as \"pre-existing\", but review.diff adds that line"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: pre-existing: shop/total.sh:2, and the unit body is pre-existing too\nFINDINGS:\n- none\n"
expect_problem "§V14: a second pre-existing claim needs its own tag" "naming says pre-existing 2 times but tags 1"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: pre-existing: shop/total.sh:2, and a second claim, pre-existing: shop/total.sh:3\nFINDINGS:\n- none\n"
expect_clean "§V14: two claims with a tag each pass"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: not pre-existing, so no new names; no pre-existing claims, 0 hits; non-pre-existing names read\nFINDINGS:\n- none\n"
expect_clean "§V14: not, no and non- before pre-existing are not claims"
set_topic naming "TOPIC: naming\nSTATUS: FAIL\nBOXES:\n- [FAIL] §N1: shop/total.sh:6 a name is unclear\nFINDINGS:\n- moved: shop/total.sh:8 the name moved without its docs\n"
expect_clean "§V14: a finding may say moved: path:line for a line the diff adds (a finding is not a claim of unchanged)"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: unchanged: shop/total.sh:22 and shop/total.sh:2 both read\nFINDINGS:\n- none\n"
expect_problem "§V14: a tag at :22 is checked at :22" "shop/total.sh:22 as \"unchanged\", but the file has no such line"
expect_not_contains "§V14: :2 is not confused with :22" "shop/total.sh:2 as" "$last_output"
# A line the diff does not add, but the base ref does not have either: the claim fails against the base.
empty_base=$(run_git commit-tree "$(git hash-object -t tree /dev/null)" -m empty)
build_round
printf 'HEAD_SHA=%s\nBASE=%s\n' "$head_sha" "$empty_base" > "$round/meta.env"
printf '' > "$round/review.diff"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: unchanged: shop/total.sh:2, read the surrounding names\nFINDINGS:\n- none\n"
expect_problem "§V14: a line the base does not have, tagged unchanged" "that exact line is not in shop/total.sh at the base ref: it is new code"
printf 'HEAD_SHA=%s\n' "$head_sha" > "$round/meta.env"
expect_problem "§V14: no BASE to check a claim against" "meta.env names no BASE"
# A real blank line at the base is a line like any other: unchanged there, it passes.
printf 'x\n\ny\n' > "$repo/shop/blank.sh"
run_git add -A && run_git commit -q -m blank
blank_base=$(run_git rev-parse HEAD)
head_sha=$blank_base
short_sha=$(run_git rev-parse --short "$head_sha")
build_round
printf 'HEAD_SHA=%s\nBASE=%s\n' "$head_sha" "$blank_base" > "$round/meta.env"
printf '' > "$round/review.diff"
add_simplicity_units
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: unchanged: shop/blank.sh:2, a blank line\nFINDINGS:\n- none\n"
expect_clean "§V14: a blank line the base has, tagged unchanged, passes"

# --- one line is not both PASS and FAIL (§V15) ------------------------------------------------------
build_round
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:6 and every name is clear\nFINDINGS:\n- none\n"
set_topic clarity "TOPIC: clarity\nSTATUS: FAIL\nBOXES:\n- [FAIL] §C1: shop/total.sh:6 a dense line\nFINDINGS:\n- shop/total.sh:6 a dense line\n"
expect_problem "§V15: a line PASS in one topic and FAIL in another" "shop/total.sh:6 is PASS in TOPIC: naming and FAIL in TOPIC: clarity"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:6, names are clear (see clarity for its shape)\nFINDINGS:\n- none\n"
expect_clean "§V15: the passing box says to see the other topic"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:6 and every name is clear\nFINDINGS:\n- none\n"
set_topic clarity "TOPIC: clarity\nSTATUS: PASS\nBOXES:\n- [PASS] §C1: read shop/total.sh:5 and found nothing\nFINDINGS:\n- shop/total.sh:6 a dense line\n"
expect_problem "§V15: a finding counts as a FAIL" "shop/total.sh:6 is PASS in TOPIC: naming and FAIL in TOPIC: clarity"
set_topic clarity "TOPIC: clarity\nSTATUS: FAIL\nBOXES:\n- [FAIL] §C1: shop/total.sh:6 a dense line\n- [PASS] §C2: shop/total.sh:6 has no ternary\nFINDINGS:\n- none\n"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:5 and every name is clear\nFINDINGS:\n- none\n"
expect_clean "§V15: PASS and FAIL boxes of the same topic on one line are not a contradiction"
set_topic clarity "TOPIC: clarity\nSTATUS: FAIL\nBOXES:\n- [FAIL] §C1: shop/total.sh:5 a dense line; shop/total.sh:6 PASS\nFINDINGS:\n- shop/total.sh:5 a dense line\n"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:6 and every name is clear\nFINDINGS:\n- none\n"
expect_clean "§V15: a line a FAIL box passes beside the one it fails is not a contradiction"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:5, name only; see correctness, clarity and security\nFINDINGS:\n- none\n"
expect_clean "§V15: the passing box names the other topic in a list after see"
set_topic naming "TOPIC: naming\nSTATUS: PASS\nBOXES:\n- [PASS] §N1: read shop/total.sh:5, name only; see correctness\nFINDINGS:\n- none\n"
expect_problem "§V15: a see-list without the failing topic still conflicts" "shop/total.sh:5 is PASS in TOPIC: naming and FAIL in TOPIC: clarity"

# --- every rule of the repo's CLAUDE.md gets a verdict (§V16) ---------------------------------------
printf '# Rules\n\n- **Settings come from the environment first.** Read the variable, then the file.\n- **No raw SQL:** use the query builder.\n- Plain bullets are not rules.\n' > "$repo/CLAUDE.md"
run_git add -A && run_git commit -q -m claude
head_sha=$(run_git rev-parse HEAD)
short_sha=$(run_git rev-parse --short "$head_sha")
build_round
printf 'TOPIC: project-conventions\nSTATUS: PASS (N/A)\nBOXES:\n- [N/A] R1: the diff reads no setting\nFINDINGS:\n- none\n' > "$round/verdicts/project-conventions.txt"
expect_problem "§V16: a CLAUDE.md rule with no verdict" "no verdict for the CLAUDE.md rule \"Settings come from the environment first\""
expect_contains "§V16: each bold-led bullet is a rule" "the CLAUDE.md rule \"No raw SQL\"" "$last_output"
expect_not_contains "§V16: a plain bullet is not" "Plain bullets" "$last_output"
printf 'TOPIC: project-conventions\nSTATUS: PASS (N/A)\nBOXES:\n- [N/A] R1: the diff reads no setting\n- [N/A] CLAUDE.md: Settings come from the environment first, none read\n- [N/A] CLAUDE.md: no raw sql in the diff, only shell\nFINDINGS:\n- none\n' > "$round/verdicts/project-conventions.txt"
expect_clean "§V16: a box naming each rule passes"
rm "$repo/CLAUDE.md" && run_git add -A && run_git commit -q -m "drop claude"

# --- a sweep that reads the repo is run against it; a "checked" receipt is held like "grepped" ------
# The diff adds 3 files to a folder of 13 (crowded-folders.sh reads the repo root) and a near copy of
# a file already there (near-copies.sh, whose receipt says "checked").
mkdir -p "$repo/big" "$repo/lib"
for part in 1 2 3 4 5 6 7 8 9 10; do printf 'x\n' > "$repo/big/part$part.sh"; done
# Prints a small summing function named after its first argument; two names give a near copy.
print_sum_function_body() {
  local function_stem=$1
  cat <<EOF
${function_stem}_total() {
  local ${function_stem}=0
  while read -r line; do
    case "\$line" in
      ''|'#'*) continue ;;
    esac
    ${function_stem}=\$((${function_stem} + line))
  done < "\$1"
  printf '%d\n' "\$${function_stem}"
}
EOF
}
print_sum_function_body total > "$repo/lib/sum.sh"
# A second near copy: near-copies.sh then reports two hits at lib/add.sh:1, and a receipt counts it once.
print_sum_function_body tally > "$repo/lib/tally.sh"
run_git add -A && run_git commit -q -m "sweep repo base"
base=$(run_git rev-parse HEAD)
for part in 11 12 13; do printf 'x\n' > "$repo/big/part$part.sh"; done
print_sum_function_body count > "$repo/lib/add.sh"
run_git add -A && run_git commit -q -m "sweep repo change"
head_sha=$(run_git rev-parse HEAD)
short_sha=$(run_git rev-parse --short "$head_sha")
build_round
set_topic structure "TOPIC: structure\nSTATUS: PASS\nBOXES:\n- [PASS] §S23: the new parts sit with their siblings\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_contains "sweeps: a sweep that takes the repo root is run against it" "crowded-folders.sh finds 1 hit(s) in review.diff but no \"grepped crowded folders: 1 hits\" receipt" "$last_output"
set_topic structure "TOPIC: structure\nSTATUS: PASS\nBOXES:\n- [PASS] §S23: grepped crowded folders: 1 hit: big/part11.sh:1 the parts stay flat, one per step\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_not_contains "sweeps: a repo-root sweep's counted receipt passes" "crowded folders" "$last_output"
set_topic simplicity "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: no copies\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_contains "sweeps: a checked sweep with hits and no receipt names its own verb" "no \"checked near copies: 1 hits\" receipt" "$last_output"
set_topic simplicity "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: checked near copies: 0 hits\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_contains "sweeps: a checked receipt with a short count" "\"checked near copies: 0 hits\" but near-copies.sh finds 1 in review.diff" "$last_output"
set_topic simplicity "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: checked near copies: 1 hit: lib/add.sh:1 kept, it sums another column\nFINDINGS:\n- none\n"
run_verify "$round" "$repo"
expect_not_contains "sweeps: a checked receipt with a verdict per hit passes" "near copies" "$last_output"

# list_added_locations on a diff that is not there fails with a message and a non-zero exit, not an empty list.
missing_diff_status=0
# shellcheck source=../scripts/lib/location.sh
missing_diff_output=$( (. "$scripts/lib/location.sh"; list_added_locations "$work_dir/no-such.diff") 2>&1 ) || missing_diff_status=$?
expect_eq "a missing diff makes list_added_locations exit non-zero" 2 "$missing_diff_status"
expect_contains "and it says which diff it could not read" "location.sh: cannot read the diff $work_dir/no-such.diff" "$missing_diff_output"

# --- repeated literals (simplicity §P1) ----------------------------------------
# A test line that copies a message another tracked file holds: the round needs a
# "grepped repeated literals: 1 hits" receipt with a verdict for that line.
printf 'MESSAGE="Thanks for the order, it ships today"\n' > "$repo/shop/messages.sh"
run_git add shop/messages.sh
build_round
# shellcheck disable=SC2016 # $out is diff text, not a variable here.
printf 'diff --git a/tests/total.test.sh b/tests/total.test.sh\nnew file mode 100644\n--- /dev/null\n+++ b/tests/total.test.sh\n@@ -0,0 +1,1 @@\n+expect_eq "Thanks for the order, it ships today" "$out"\n' > "$round/review.diff"
set_topic simplicity "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: no duplication\nFINDINGS:\n- none\n"
expect_problem "repeated literals: a hit and no receipt" "repeated-literals.sh finds 1 hit(s) in review.diff but no \"grepped repeated literals: 1 hits\" receipt"
set_topic simplicity "TOPIC: simplicity\nSTATUS: FAIL\nBOXES:\n- [FAIL] §P1: grepped repeated literals: 1 hits: tests/total.test.sh:1 copies shop/messages.sh, read MESSAGE\nFINDINGS:\n- 🟠 tests/total.test.sh:1 copies the message\n"
run_verify "$round" "$repo"
expect_not_contains "repeated literals: a receipt with a verdict for the hit raises nothing about it" "repeated literal" "$last_output"
set_topic simplicity "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: grepped repeated literals: 0 hits\nFINDINGS:\n- none\n"
expect_problem "repeated literals: a receipt that says 0 when the script finds 1" "\"grepped repeated literals: 0 hits\" but repeated-literals.sh finds 1 in review.diff"
run_git rm -q --cached shop/messages.sh && rm "$repo/shop/messages.sh"


# --- simplicity: every unit answered with three answers (L5) ----------------------------------------------------------
build_round
write_own_simplicity_block "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: checked near copies: 0 hits\nFINDINGS:\n- none\n"
run_verify --topics simplicity "$round" "$repo"
expect_contains "simplicity: a block with no answer for a listed unit fails" "no line (keep: or finding:)" "$last_output"
set_topic simplicity "TOPIC: simplicity\nSTATUS: PASS\nBOXES:\n- [PASS] §P1: checked near copies: 0 hits\nFINDINGS:\n- none\n"
run_verify --topics simplicity "$round" "$repo"
expect_not_contains "simplicity: a block with three answers per unit raises nothing about units" "unit:" "$last_output"
sed 's/one caller: no prop or branch for one caller, read the callers/one caller: used by several callers/' "$round/verdicts/simplicity.txt" > "$work_dir/stock-simplicity.txt"
cp "$work_dir/stock-simplicity.txt" "$round/verdicts/simplicity.txt"
run_verify --topics simplicity "$round" "$repo"
expect_contains "simplicity: a stock one-caller answer fails" "a stock reason" "$last_output"

finish

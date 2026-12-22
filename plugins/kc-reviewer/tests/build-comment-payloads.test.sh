#!/usr/bin/env bash
# Tests scripts/build-comment-payloads.sh with fixtures/build-comment-payloads/:
# valid drafts (single line, range, old side, new file, context line) become
# checked comments gathered into one review payload plus one approval command,
# with a body only when --body-file gives one; a line outside every hunk, a path not in the
# diff and an empty body each fail alone, and a mixed file lists every failing
# draft and writes nothing. No gh is on PATH: the script must never call it.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
builder="$(dirname "$tests_dir")/scripts/build-comment-payloads.sh"
fixtures="$tests_dir/fixtures/build-comment-payloads"
head_sha=1111111111111111111111111111111111111111
require_jq

# A gh that fails the test if the builder ever calls it.
trap_bin="$work_dir/trap-bin"
mkdir -p "$trap_bin"
printf '#!/usr/bin/env bash\necho called >> "%s/gh-called"\nexit 1\n' "$work_dir" > "$trap_bin/gh"
chmod +x "$trap_bin/gh"
export PATH="$trap_bin:$PATH"

# --- valid drafts ---------------------------------------------------------------
# The component draft carries a capture of the running app, which the format check asks for.
printf 'png' > "$work_dir/header.png"
valid="$work_dir/valid.json"
jq --arg seen "$work_dir/header.png" 'map(if (.path | endswith(".tsx")) then . + {seen: $seen} else . end)' "$fixtures/valid.json" > "$valid"
out="$work_dir/out"
bash "$builder" "$valid" "$fixtures/review.diff" "$head_sha" --pr 12 --out-dir "$out" > "$work_dir/valid.txt"
sed "s|{out}|$out|g" "$fixtures/expected-valid.txt" > "$work_dir/expected-valid.txt"
expect_file "valid: one checked comment per draft, one review and one approval command" "$work_dir/expected-valid.txt" "$work_dir/valid.txt"
expect_contains "valid: after the command, the user is asked whether the work item changes hands" \
  "ask the user whether the work item this pull request is for changes hands" "$(cat "$work_dir/valid.txt")"
expect_file "valid: a range payload carries start_line and start_side" "$fixtures/expected-comment-2.json" "$out/comment-2.json"
expect_file "valid: an old-side payload keeps side LEFT" "$fixtures/expected-comment-3.json" "$out/comment-3.json"
expect_eq "valid: a single-line payload has exactly the five fields" "body,commit_id,line,path,side" \
  "$(jq -r 'keys | join(",")' "$out/comment-1.json")"

expect_eq "valid: the review is a COMMENT with every comment and no body" "COMMENT,5,false,1111111111111111111111111111111111111111" \
  "$(jq -r '[.event, (.comments | length), has("body"), .commit_id] | map(tostring) | join(",")' "$out/review.json")"
# shellcheck source=../scripts/lib/file-sha256.sh
expect_eq "valid: the review carries the stamp the post guard checks" \
  "$(. "$(dirname "$builder")/lib/file-sha256.sh"; print_file_sha256 "$out/review.json")" \
  "$(cat "$out/review.json.checked")"
expect_eq "valid: review comments carry no commit_id of their own" "false" \
  "$(jq -r '[.comments[] | has("commit_id")] | any | tostring' "$out/review.json")"
expect_eq "valid: review comments keep their order and range fields" "3,2-4,2,1,5" \
  "$(jq -r '[.comments[] | if .start_line then "\(.start_line)-\(.line)" else "\(.line)" end] | join(",")' "$out/review.json")"

printf 'A note about the PR as a whole.\n' > "$work_dir/body.md"
bash "$builder" "$valid" "$fixtures/review.diff" "$head_sha" --pr 12 --body-file "$work_dir/body.md" --out-dir "$work_dir/out-body" > "$work_dir/body.txt"
expect_eq "body: --body-file puts the body on the review" "A note about the PR as a whole." \
  "$(jq -r '.body' "$work_dir/out-body/review.json")"
expect_contains "body: the summary line says it has a body" "one review, 5 comment(s), with a body" "$(cat "$work_dir/body.txt")"
printf '  \n' > "$work_dir/blank.md"
bash "$builder" "$valid" "$fixtures/review.diff" "$head_sha" --pr 12 --body-file "$work_dir/blank.md" --out-dir "$work_dir/out-blank" > /dev/null
expect_eq "body: a blank body file adds no body" "false" "$(jq -r 'has("body") | tostring' "$work_dir/out-blank/review.json")"

mkdir -p "$work_dir/tmp"
TMPDIR="$work_dir/tmp" bash "$builder" "$valid" "$fixtures/review.diff" "$head_sha" --pr 12 > /dev/null
if [ -f "$work_dir/tmp/kc-review-$head_sha/comment-5.json" ]; then
  record "valid: default out dir is \$TMPDIR/kc-review-<sha>" ok
else
  record "valid: default out dir is \$TMPDIR/kc-review-<sha>" fail "no comment-5.json under $work_dir/tmp/kc-review-$head_sha"
fi

# --- invalid drafts -------------------------------------------------------------
# Runs the builder on <drafts> and records its status and stderr.
run_invalid() {
  local drafts=$1 out_dir=$2
  set +e
  bash "$builder" "$drafts" "$fixtures/review.diff" "$head_sha" --pr 12 --out-dir "$out_dir" > "$work_dir/stdout.txt" 2> "$work_dir/stderr.txt"
  invalid_status=$?
  set -e
}

# Checks draft <index> of invalid.json on its own: exit 1, its message, no files.
check_single_invalid() {
  local label=$1 draft_index=$2 expected_message=$3 single_out="$work_dir/out-single-$2"
  jq ".[$draft_index:$((draft_index + 1))]" "$fixtures/invalid.json" > "$work_dir/single.json"
  run_invalid "$work_dir/single.json" "$single_out"
  expect_eq "$label: exits 1" 1 "$invalid_status"
  expect_contains "$label: names the problem" "$expected_message" "$(cat "$work_dir/stderr.txt")"
  if [ -e "$single_out" ]; then
    record "$label: writes nothing" fail "$single_out exists"
  else
    record "$label: writes nothing" ok
  fi
}
check_single_invalid "line outside every hunk" 1 \
  "draft 1 (src/widgets/list.ts:10): line 10 is not on the RIGHT side of any hunk in src/widgets/list.ts"
check_single_invalid "path not in the diff" 2 \
  "draft 1 (src/other.ts:1): path src/other.ts is not in the diff"
check_single_invalid "empty body" 3 \
  "draft 1 (src/widgets/list.ts:3): body is empty"

mixed_out="$work_dir/out-mixed"
run_invalid "$fixtures/invalid.json" "$mixed_out"
expect_eq "mixed: exits 1" 1 "$invalid_status"
expect_file "mixed: every failing draft listed, the valid one not" "$fixtures/expected-invalid.txt" "$work_dir/stderr.txt"
expect_eq "mixed: nothing on stdout" "" "$(cat "$work_dir/stdout.txt")"
if [ -e "$mixed_out" ]; then
  record "mixed: writes no payload, not even for the valid draft" fail "$mixed_out exists"
else
  record "mixed: writes no payload, not even for the valid draft" ok
fi

# --- usage errors ---------------------------------------------------------------
check_status() {
  local label=$1 expected=$2 status
  shift 2
  set +e
  bash "$builder" "$@" > /dev/null 2>&1
  status=$?
  set -e
  expect_eq "$label" "$expected" "$status"
}
check_status "usage: no arguments exits 2" 2
check_status "usage: missing --pr exits 2" 2 "$valid" "$fixtures/review.diff" "$head_sha"
check_status "usage: a short SHA exits 2" 2 "$valid" "$fixtures/review.diff" 1111111 --pr 12
check_status "usage: an unreadable body file exits 2" 2 "$valid" "$fixtures/review.diff" "$head_sha" --pr 12 --body-file "$work_dir/missing.md"
check_status "usage: a drafts file that is not an array exits 2" 2 "$fixtures/expected-comment-2.json" "$fixtures/review.diff" "$head_sha" --pr 12

if [ -e "$work_dir/gh-called" ]; then
  record "gh was never called" fail "the builder invoked gh"
else
  record "gh was never called" ok
fi

# A draft anchored on a real line but written against kc-reviewer:comment-on-pr's format gets no payload.
jq '.[0:1] | .[0].body = "**suggestion:**\nCould we name this `widgetTotal` \u2014 it reads as a value?"' "$valid" > "$work_dir/em-dash.json"
format_status=0
bash "$builder" "$work_dir/em-dash.json" "$fixtures/review.diff" "$head_sha" --pr 12 --out-dir "$work_dir/out-format" 2> "$work_dir/format.err" > /dev/null || format_status=$?
expect_eq "format: a well-anchored draft with an em dash fails" 1 "$format_status"
expect_contains "format: the em dash is named" "has an em dash" "$(cat "$work_dir/format.err")"
expect_eq "format: nothing is written" "absent" "$([ -e "$work_dir/out-format/review.json" ] && echo present || echo absent)"

# kc-handbook:write-for-humans' script runs over the set (§WH7, §WH4): two drafts that open the same way, or a draft
# with a step word, get no payload.
jq '.[0:2] | .[0].body = "**suggestion:**\nCould we name this total? It reads like a count." | .[1].body = "**nitpick:**\nCould we use the list helper here? It skips archived items."' "$valid" > "$work_dir/same-opener.json"
writing_status=0
bash "$builder" "$work_dir/same-opener.json" "$fixtures/review.diff" "$head_sha" --pr 12 --out-dir "$work_dir/out-writing" 2> "$work_dir/writing.err" > /dev/null || writing_status=$?
expect_eq "§WH7 writing: two drafts that open the same way fail" 1 "$writing_status"
expect_contains "§WH7 writing: the later draft is named" "draft 2: opens the same way as draft 1" "$(cat "$work_dir/writing.err")"
expect_eq "§WH7 writing: nothing is written" "absent" "$([ -e "$work_dir/out-writing/review.json" ] && echo present || echo absent)"
jq '.[0:1] | .[0].body = "**suggestion:**\nThe total is recounted each time it is shown. The count is enqueued twice."' "$valid" > "$work_dir/step-word.json"
step_status=0
bash "$builder" "$work_dir/step-word.json" "$fixtures/review.diff" "$head_sha" --pr 12 --out-dir "$work_dir/out-step" 2> "$work_dir/step.err" > /dev/null || step_status=$?
expect_eq "§WH4 writing: a draft with a step word fails" 1 "$step_status"
expect_contains "§WH4 writing: the step word is named" 'uses the step word "enqueued"' "$(cat "$work_dir/step.err")"

# Run from the repo the comments are for, a suggested name one letter from an existing one gets
# no payload either (check-draft-names.sh).
names_repo="$work_dir/names-repo"
mkdir -p "$names_repo"
echo 'export const widgetTotals = (cart) => cart.widgets.length' > "$names_repo/widgets.ts"
git -C "$names_repo" init -q
git -C "$names_repo" add -A
git -C "$names_repo" -c user.name=t -c user.email=t@example.com commit -q -m base
names_sha=$(git -C "$names_repo" rev-parse HEAD)
jq '.[0:1] | .[0].body = "**suggestion:**\nCould we name this `widgetTotal`? It reads as a value."' "$valid" > "$work_dir/near-name.json"
names_status=0
(cd "$names_repo" && bash "$builder" "$work_dir/near-name.json" "$fixtures/review.diff" "$names_sha" --pr 12 --out-dir "$work_dir/out-names") 2> "$work_dir/names.err" > /dev/null || names_status=$?
expect_eq "names: a draft suggesting a near twin of an existing name fails" 1 "$names_status"
expect_contains "names: the existing name is given" "one letter from \`widgetTotals\`" "$(cat "$work_dir/names.err")"
expect_eq "names: nothing is written" "absent" "$([ -e "$work_dir/out-names/review.json" ] && echo present || echo absent)"

# --- the code check runs from the repo (kc-reviewer:comment-on-pr §PC5) -------------------------------------
code_repo=$work_dir/code-repo
git init -q "$code_repo"
printf 'line one\nline two\n' > "$code_repo/cart.rb"
git -C "$code_repo" add -A
git -C "$code_repo" -c user.email=t@example.com -c user.name=t commit -q -m one
code_sha=$(git -C "$code_repo" rev-parse HEAD)
printf 'diff --git a/cart.rb b/cart.rb\n--- a/cart.rb\n+++ b/cart.rb\n@@ -1,2 +1,2 @@\n line one\n-line two\n+line 2\n' > "$work_dir/code.diff"
jq -n '[{path: "cart.rb", line: 2, covered: "read the description: it does not mention the discount", body: "**question**:\nCould this use `discount(cart) { false }` here?"}]' > "$work_dir/invented-code.json"
code_status=0
(cd "$code_repo" && bash "$builder" "$work_dir/invented-code.json" "$work_dir/code.diff" "$code_sha" --pr 12 --out-dir "$work_dir/out-code") > /dev/null 2> "$work_dir/code-stderr.txt" || code_status=$?
expect_eq "§PC5: the builder refuses code found nowhere in the repo" 1 "$code_status"
expect_contains "§PC5: it says why" "appears nowhere in the repo" "$(cat "$work_dir/code-stderr.txt")"
jq '.[0].new = "the comment says it is new"' "$work_dir/invented-code.json" > "$work_dir/new-code.json"
new_status=0
(cd "$code_repo" && bash "$builder" "$work_dir/new-code.json" "$work_dir/code.diff" "$code_sha" --pr 12 --out-dir "$work_dir/out-new") > /dev/null 2>&1 || new_status=$?
expect_eq "§PC5: new code with a reason builds" 0 "$new_status"

finish

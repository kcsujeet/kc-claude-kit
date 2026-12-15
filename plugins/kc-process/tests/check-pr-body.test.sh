#!/usr/bin/env bash
# shellcheck disable=SC2016 # single-quoted text holds literal Markdown backticks, not expansions
# Tests scripts/check-pr-body.sh, the check behind kc-process:ready-for-human-review §H10: a long,
# file-listing, diff-restating or essay-style description, or one naming a merged PR as a
# dependency, fails; a short one passes; §H9: one with no video fails on a branch that changes a
# rendered UI file, unless the receipt holds the person's recorded no; the hook denies `gh pr create|edit` with a failing body file.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
script="$(dirname "$tests_dir")/scripts/check-pr-body.sh"
require_jq

# A fake gh on PATH: #12 is merged, #13 is open; any other call fails.
mkdir -p "$work_dir/bin"
cat > "$work_dir/bin/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "pr view 12 "*) echo MERGED ;;
  "pr view 13 "*) echo OPEN ;;
  *) exit 1 ;;
esac
EOF
chmod +x "$work_dir/bin/gh"
export PATH="$work_dir/bin:$PATH"

# check_verdict <body-file>: pass or fail, with the output kept in last-output.
check_verdict() {
  if bash "$script" check "$1" > "$work_dir/last-output" 2>&1; then echo pass; else echo fail; fi
}
run_hook() {
  local output
  output=$(jq -cn --arg command "$1" --arg cwd "$work_dir" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, tool_input: {command: $command}}' | bash "$script")
  printf '%s' "$output" > "$work_dir/last-output"
  if grep -q '"permissionDecision":"deny"' <<< "$output"; then echo deny; else echo allow; fi
}

printf 'ABC-1\n\nhttps://github.com/user-attachments/assets/1b2c3d4e\n\n## What changed\n- Shows the order total on the receipt.\n\n## How to test\n```bash\nnpm test\n```\n\n## Dependencies\n- Needs #13 first.\n' > "$work_dir/short.md"
expect_eq "§H10: a short description with a test command and an open dependency passes" pass "$(check_verdict "$work_dir/short.md")"

printf 'walkthrough.mp4\n' > "$work_dir/long.md"
for n in $(seq 1 16); do printf -- '- point %s\n' "$n" >> "$work_dir/long.md"; done
expect_eq "§H10: more bullets than the cap fails" fail "$(check_verdict "$work_dir/long.md")"
expect_contains "the bullet cap is named" "16 bullets (cap 15)" "$(cat "$work_dir/last-output")"
expect_eq "§H10: the cap can be raised" pass "$(KC_PR_BODY_MAX_BULLETS=20 bash "$script" check "$work_dir/long.md" > /dev/null && echo pass || echo fail)"

printf '## Files\n- `app/orders/total.rb`: sums lines\n- app/orders/receipt.ts\n- `spec/orders/total_spec.rb`\n' > "$work_dir/paths.md"
expect_eq "§H10: a list of file paths fails" fail "$(check_verdict "$work_dir/paths.md")"
expect_contains "the path list is named" "a list of 3 file paths" "$(cat "$work_dir/last-output")"

printf '## Change\n```ruby\ndef total = lines.sum(&:price)\n```\n' > "$work_dir/code.md"
expect_eq "§H10: a source code block restating the diff fails" fail "$(check_verdict "$work_dir/code.md")"
printf '## Change\n```\n- old_total\n+ new_total\n```\n' > "$work_dir/plus-minus.md"
expect_eq "§H10: an unlabelled block of +/- lines fails" fail "$(check_verdict "$work_dir/plus-minus.md")"

printf '## What changed\n- Totals.\n\n## Risk\nLow, because the total was already summed.\n' > "$work_dir/risk.md"
expect_eq "§H10: a Risk section fails" fail "$(check_verdict "$work_dir/risk.md")"
printf "## Why it's safe\nNothing reads it yet.\n" > "$work_dir/safe.md"
expect_eq "§H10: a why-it's-safe section fails" fail "$(check_verdict "$work_dir/safe.md")"

printf '## Merge order\n1. #12\n2. this PR\n\nwalkthrough.mp4\n' > "$work_dir/merged-dep.md"
expect_eq "§H10: a merged PR listed as a dependency fails" fail "$(check_verdict "$work_dir/merged-dep.md")"
expect_contains "the merged PR is named" "#12 is listed as a dependency but is already merged" "$(cat "$work_dir/last-output")"
printf '## What changed\n- Follows up on #12.\n\nwalkthrough.mp4\n' > "$work_dir/merged-mention.md"
expect_eq "§H10: a merged PR mentioned outside the dependencies passes" pass "$(check_verdict "$work_dir/merged-mention.md")"
expect_eq "§H10: without gh the dependency part is skipped" pass "$(PATH=/usr/bin:/bin bash "$script" check "$work_dir/merged-dep.md" > /dev/null && echo pass || echo fail)"

# §H9: a branch that changes a file people see rendered needs a video, unless the receipt for HEAD
# holds the person's recorded no; a branch with no such file needs none.
# make_repo <dir> <file>...: a repo whose branch `work` adds the files on top of main.
make_repo() {
  local dir=$1 file; shift
  git init -q -b main "$dir"
  git -C "$dir" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m base
  git -C "$dir" checkout -q -b work
  for file in "$@"; do mkdir -p "$dir/$(dirname "$file")"; echo x > "$dir/$file"; done
  git -C "$dir" add -A
  git -C "$dir" -c user.name=t -c user.email=t@example.test commit -q -m work
}
# check_in_repo <dir> <body-file>: pass or fail, run from inside <dir>.
check_in_repo() { (cd "$1" && bash "$script" check "$2" > "$work_dir/last-output" 2>&1 && echo pass || echo fail); }
video_repo="$work_dir/video-repo"
make_repo "$video_repo" app/page.tsx lib/total.rb
printf '## What changed\n- Totals.\n\n![the receipt](https://github.com/user-attachments/assets/1b2c3d4e)\n' > "$work_dir/image-only.md"
expect_eq "§H9: a UI change with only a screenshot fails" fail "$(check_in_repo "$video_repo" "$work_dir/image-only.md")"
expect_contains "the missing video is named" "no walkthrough video" "$(cat "$work_dir/last-output")"
printf '## What changed\n- Totals.\n' > "$work_dir/none.md"
expect_eq "§H9: a UI change with no media fails" fail "$(check_in_repo "$video_repo" "$work_dir/none.md")"
for video in 'https://github.com/user-attachments/assets/9f8e7d6c' '[demo](https://github.com/user-attachments/assets/9f8e7d6c)' 'https://example.test/demo.webm' 'https://example.test/demo.MOV?raw=1' '<video src="demo.mp4"></video>'; do
  printf '## What changed\n- Totals.\n\n%s\n' "$video" > "$work_dir/with-video.md"
  expect_eq "§H9: a video link passes ($video)" pass "$(check_in_repo "$video_repo" "$work_dir/with-video.md")"
done
no_ui_repo="$work_dir/no-ui-repo"
make_repo "$no_ui_repo" lib/total.rb scripts/build.sh README.md app/page.test.tsx app/page.stories.tsx
expect_eq "§H9, §G10: a branch with no rendered UI file needs no video and no recorded no" pass "$(check_in_repo "$no_ui_repo" "$work_dir/none.md")"
no_ui_hook=$(jq -cn --arg command "gh pr create --title T --body-file $work_dir/none.md" --arg cwd "$no_ui_repo" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, tool_input: {command: $command}}' | bash "$script")
expect_eq "hook: a no-UI branch with no video is allowed" "" "$no_ui_hook"
# The hook judges the repo the command runs in: a `cd` before `gh pr` moves it, both ways.
# run_hook_after_cd <session folder> <cd target>: the hook on a body with no video.
run_hook_after_cd() {
  jq -cn --arg command "cd $2 && gh pr create --title T --body-file $work_dir/none.md" --arg cwd "$1" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, tool_input: {command: $command}}' | bash "$script"
}
expect_eq "hook: cd from a UI repo into a no-UI repo needs no video" "" "$(run_hook_after_cd "$video_repo" "$no_ui_repo")"
expect_contains "hook: cd from a no-UI repo into a UI repo still needs one" "§H9" "$(run_hook_after_cd "$no_ui_repo" "$video_repo")"
video_head=$(git -C "$video_repo" rev-parse HEAD)
export KC_READY_DIR="$work_dir/receipts"
mkdir -p "$KC_READY_DIR"
printf 'sha=%s\nclean=yes\n' "$video_head" > "$KC_READY_DIR/$video_head"
expect_eq "§H9: a receipt with no recorded no does not excuse a missing video" fail "$(check_in_repo "$video_repo" "$work_dir/none.md")"
printf 'sha=%s\nclean=yes\nno-video=no video, it is a copy change\n' "$video_head" > "$KC_READY_DIR/$video_head"
expect_eq "§H9: the person's recorded no excuses a missing video" pass "$(check_in_repo "$video_repo" "$work_dir/none.md")"
# run_hook_in_repo [<transcript>]: the hook on a body with no video, in the video repo.
run_hook_in_repo() {
  jq -cn --arg command "gh pr edit 7 --body-file $work_dir/none.md" --arg cwd "$video_repo" --arg transcript "${1:-}" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, transcript_path: $transcript, tool_input: {command: $command}}' | bash "$script"
}
expect_eq "hook: the recorded no lets a body with no video through" "" "$(run_hook_in_repo)"
rm "$KC_READY_DIR/$video_head"
expect_contains "hook: with no recorded no, the denial names §H9" "§H9" "$(run_hook_in_repo)"
# The branch's approved plan (process-plan.sh) that skips the video excuses it too, in hook mode.
plan_words="yes, no video for this one"
plan_file=$(bash "$(dirname "$script")/process-plan.sh" path --dir "$video_repo")
mkdir -p "$(dirname "$plan_file")"
printf -- '- [x] §SH17 approval: "%s"\n- path: app/\n- path: lib/\n- step review: 1 | reason: small\n- step walk: skip | reason: x\n- step video: %s | reason: copy only\n- step rework: skip | reason: x\n' "$plan_words" skip > "$plan_file"
{ typed_entry "write the PR body"; typed_entry "$plan_words"; } > "$work_dir/plan-transcript.jsonl"
expect_eq "hook: an approved plan that skips the video lets the body through" "" "$(run_hook_in_repo "$work_dir/plan-transcript.jsonl")"
sed -i.bak 's/^- step video: skip/- step video: do/' "$plan_file"
expect_contains "hook: a plan that does the video still needs one" "§H9" "$(run_hook_in_repo "$work_dir/plan-transcript.jsonl")"
rm -f "$plan_file" "$plan_file.bak"
# The person's typed "approve no video" with KC_NO_VIDEO=1 skips the video with no receipt (no finished review).
run_no_video_hook() {
  jq -cn --arg command "$1 gh pr create --title T --body-file $work_dir/none.md" --arg cwd "$video_repo" --arg transcript "$2" '{hook_event_name: "PreToolUse", tool_name: "Bash", cwd: $cwd, transcript_path: $transcript, tool_input: {command: $command}}' | bash "$script"
}
{ typed_entry "open the PR"; typed_entry "approve no video"; } > "$work_dir/no-video-transcript.jsonl"
{ typed_entry "open the PR"; typed_entry "go ahead"; } > "$work_dir/other-transcript.jsonl"
expect_eq "hook: KC_NO_VIDEO=1 with the typed phrase skips the video" "" "$(run_no_video_hook KC_NO_VIDEO=1 "$work_dir/no-video-transcript.jsonl")"
expect_contains "hook: KC_NO_VIDEO=1 without the typed phrase is still denied" "§H9" "$(run_no_video_hook KC_NO_VIDEO=1 "$work_dir/other-transcript.jsonl")"
expect_contains "hook: the typed phrase without the token is still denied" "§H9" "$(run_no_video_hook "" "$work_dir/no-video-transcript.jsonl")"
expect_contains "hook: the denial names the phrase to type" "approve no video" "$(run_no_video_hook "" "$work_dir/other-transcript.jsonl")"

expect_eq "hook: gh pr create with a failing body file is denied" deny "$(run_hook 'gh pr create --title T --body-file risk.md')"
expect_contains "the denial names §H10" "§H10" "$(cat "$work_dir/last-output")"
expect_eq "hook: gh pr edit -F with a failing body file is denied" deny "$(run_hook 'gh pr edit 7 -F code.md')"
expect_eq "hook: a passing body file is allowed" allow "$(run_hook 'gh pr create --title T --body-file short.md')"
expect_eq "hook: an inline body is not read" allow "$(run_hook 'gh pr create --title T --body "## Risk"')"
expect_eq "hook: other commands pass" allow "$(run_hook 'gh pr view 7 --body-file risk.md')"
expect_eq "hook: a missing body file is not blocked" allow "$(run_hook 'gh pr edit 7 --body-file gone.md')"

finish

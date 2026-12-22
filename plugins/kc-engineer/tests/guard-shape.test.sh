#!/usr/bin/env bash
# Tests hooks/guard-shape.sh, the edit guard. On a branch other than the default one every edit to a file inside the
# checkout (source, test, docs, scripts) is denied until the work has its approval on file:
#   - a task: the shape file's §SH17 approval words must be the whole of a message the person typed in the session
#     transcript (never the agent's own words, a relayed message, a piece of a longer message, or a trivial: line),
#     the plan (steps and paths) must be complete, and the work must stay inside the approved paths (growth voids
#     the approval until a new typed approval);
#   - a look-back (a lesson* branch): the ledger's lookback-feedback.tsv approved line, typed by the person and
#     naming the look-back; a shape approval never opens it and look-back words never open a task.
# Reads the Edit, Write and MultiEdit tools and best effort Bash and REPL writes. Never denies the default branch,
# a detached head, a path outside a checkout, a git-dir file (the shape file, the ledger folder), a read, or a
# machine with no jq.
set -u

tests_dir=$(cd "$(dirname "$0")" && pwd)
plugin_dir=$(dirname "$tests_dir")
hook="$plugin_dir/hooks/guard-shape.sh"
skill="$plugin_dir/skills/shape-the-change/SKILL.md"
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
export KC_PERSON_ENTRIES_DIR=$work_dir/person-entries
# The hook falls back to its own cwd when a path has no existing folder: keep that outside any checkout.
cd "$work_dir" || exit 1

failures=0
passes=0

repo="$work_dir/shop"
git init -q -b main "$repo"
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
git -C "$repo" checkout -q -b feature/fulfilment-mode
shape_dir="$repo/.git/kc-shape/feature"
mkdir -p "$shape_dir" "$repo/app/orders" "$repo/spec"
shape_file="$shape_dir/fulfilment-mode.md"
unset KC_LEDGER_DIR

build_typed_entry() { jq -nc --arg text "$1" '{type: "user", timestamp: "2099-01-01T00:00:00.000Z", message: {role: "user", content: $text}}'; }
build_relayed_entry() { jq -nc --arg text "Another Claude session sent a message: $1" '{type: "user", isMeta: true, message: {role: "user", content: [{type: "text", text: $text}]}}'; }
build_assistant_entry() { jq -nc --arg text "$1" '{type: "assistant", message: {role: "assistant", content: [{type: "text", text: $text}]}}'; }
transcript="$work_dir/session.jsonl"
approval_words="yes, shape B with one round"
# write_transcript <message>...: the task first, then what the person typed.
write_transcript() { { build_typed_entry "build fulfilment mode"; for message in "$@"; do build_typed_entry "$message"; done; } > "$transcript"; }
# write_plan [<approval words> [<path prefix>...]]: the shape file's approval line and a complete plan.
write_plan() {
  local words=${1-$approval_words}
  [ "$#" -eq 0 ] || shift
  [ "$#" -gt 0 ] || set -- app/ spec/
  {
    printf '# Fulfilment mode\n\n'
    [ -z "$words" ] || printf -- '- [x] §SH17 approval: "%s" (shop owner, in chat)\n' "$words"
    printf '\n## Plan\n\n'
    for prefix in "$@"; do printf -- '- path: %s\n' "$prefix"; done
    printf -- '- step review: 1 | reason: one place knows the rule\n- step qa: do | reason: staff see the mode\n- step video: skip | reason: no new screen\n- step rework: skip | reason: small change\n'
  } > "$shape_file"
}

build_tool_payload() { jq -n --arg tool "$1" --arg path "$2" --arg cwd "$repo" --arg transcript "$transcript" '{tool_name: $tool, cwd: $cwd, transcript_path: $transcript, tool_input: {file_path: $path}}'; }
build_bash_payload() { jq -n --arg command "$1" --arg cwd "${2:-$repo}" --arg transcript "$transcript" '{tool_name: "Bash", cwd: $cwd, transcript_path: $transcript, tool_input: {command: $command}}'; }
build_repl_payload() { jq -n --arg code "$1" --arg cwd "$repo" --arg transcript "$transcript" '{tool_name: "REPL", cwd: $cwd, transcript_path: $transcript, tool_input: {code: $code}}'; }

no_jq_bin="$work_dir/no-jq-bin"
mkdir -p "$no_jq_bin"
for tool in bash cat dirname; do ln -s "$(command -v "$tool")" "$no_jq_bin/$tool"; done

# expect_hook_verdict <allow|deny> <label> <payload> [nojq]
expect_hook_verdict() {
  local expectation=$1 label=$2 payload=$3 mode=${4:-jq} output verdict
  if [ "$mode" = nojq ]; then
    output=$(printf '%s' "$payload" | PATH="$no_jq_bin" bash "$hook" 2>&1)
  else
    output=$(printf '%s' "$payload" | bash "$hook" 2>&1)
  fi
  verdict="unexpected: $output"
  [ -z "$output" ] && verdict=allow
  if printf '%s' "$output" | grep -q '"permissionDecision":"deny"' && printf '%s' "$output" | jq -e . >/dev/null 2>&1; then
    verdict=deny
  fi
  if [ "$verdict" = "$expectation" ]; then
    echo "ok   [$mode] $label"; passes=$((passes + 1))
  else
    echo "FAIL [$mode] $label: expected $expectation, got $verdict"; failures=$((failures + 1))
  fi
  last_output=$output
}
expect_reason() {
  if printf '%s' "$last_output" | jq -r '.hookSpecificOutput.permissionDecisionReason' 2>/dev/null | grep -qF -- "$2"; then
    echo "ok   $1"; passes=$((passes + 1))
  else
    echo "FAIL $1: missing '$2' in: $last_output"; failures=$((failures + 1))
  fi
}

source_file="$repo/app/orders/fulfilment.ts"

expect_not_reason() {
  if printf '%s' "$last_output" | jq -r '.hookSpecificOutput.permissionDecisionReason' 2>/dev/null | grep -qF -- "$2"; then
    echo "FAIL $1: found '$2' in: $last_output"; failures=$((failures + 1))
  else
    echo "ok   $1"; passes=$((passes + 1))
  fi
}

# No shape file: every file inside the checkout is held, tests and docs included.
write_transcript "$approval_words"
expect_hook_verdict deny "no shape file: Edit of a source file is denied" "$(build_tool_payload Edit "$source_file")"
expect_reason "the reason names the missing shape file" "no shape file at"
expect_hook_verdict deny "no shape file: Write of a new source file is denied" "$(build_tool_payload Write "$repo/app/new/unit.rb")"
expect_hook_verdict deny "no shape file: MultiEdit is denied" "$(build_tool_payload MultiEdit "$repo/lib/pricing.py")"
expect_hook_verdict deny "no shape file: a test file is held too" "$(build_tool_payload Edit "$repo/app/orders/fulfilment.test.ts")"
expect_hook_verdict deny "no shape file: a spec folder is held too" "$(build_tool_payload Write "$repo/spec/models/order_spec.rb")"
expect_hook_verdict deny "no shape file: a Markdown file is held" "$(build_tool_payload Edit "$repo/README.md")"
expect_hook_verdict deny "no shape file: a shell script is held" "$(build_tool_payload Edit "$repo/bin/run.sh")"
expect_hook_verdict deny "no shape file: a skill file is held" "$(build_tool_payload Edit "$repo/plugins/shop/skills/pricing/SKILL.md")"
expect_hook_verdict allow "no shape file: a path outside any checkout passes" "$(build_tool_payload Write "$work_dir/scratch.ts")"
expect_hook_verdict allow "no shape file: another tool passes" "$(build_tool_payload Read "$source_file")"
expect_hook_verdict allow "no shape file: the shape file itself (a git-dir file) passes" "$(build_tool_payload Write "$shape_file")"
expect_hook_verdict allow "no shape file: a plan or ledger file in the git dir passes" "$(build_tool_payload Write "$repo/.git/kc-ledger/feature-x/lookback-feedback.tsv")"
expect_hook_verdict allow "no shape file: no jq, the hook reads nothing and allows" "$(build_tool_payload Edit "$source_file")" nojq

# The approval must be the whole of a message the person typed.
write_plan "$approval_words"
write_transcript "$approval_words"
expect_hook_verdict allow "typed approval and a complete plan: Edit passes" "$(build_tool_payload Edit "$source_file")"
expect_hook_verdict allow "typed approval: a test file passes" "$(build_tool_payload Edit "$repo/app/orders/fulfilment.test.ts")"
expect_hook_verdict allow "typed approval: a Markdown file inside the paths passes" "$(build_tool_payload Edit "$repo/app/README.md")"
expect_hook_verdict allow "typed approval: a redirect passes" "$(build_bash_payload 'echo x > app/orders/fulfilment.ts')"
expect_hook_verdict allow "typed approval: a REPL write passes" "$(build_repl_payload "await write('app/orders/fulfilment.ts', 'x')")"
# Keys and paths quoted inside a longer string are content, and are not judged.
expect_hook_verdict allow "typed approval: keys and paths inside what a REPL script writes pass" "$(build_repl_payload "const body = \`load(getFields('orders.lineItems'))\`; await write('app/orders/fulfilment.ts', body); await edit('app/index.ts', 'a', '{ from: \"./lib/other.ts\" }')")"
expect_hook_verdict allow "typed approval: a REPL write whose folder is in a variable is not held" "$(build_repl_payload "const D = '$repo/lib'; await write(D + '/pricing.py', 'app/orders/x.ts')")"
expect_hook_verdict allow "typed approval: a REPL write to a folder the script does not set is not held" "$(build_repl_payload "await write(D + '/fulfilment.ts', 'x')")"
{ build_typed_entry "build fulfilment mode"; build_typed_entry "keep going"; build_assistant_entry "$approval_words"; } > "$transcript"
expect_hook_verdict deny "a self-written approval (the agent's own words) is denied" "$(build_tool_payload Edit "$source_file")"
expect_reason "the reason says the approval is not a typed message" "is not the whole of a message the person typed"
expect_reason "the reason says a worker's person approves in their own session, never in the worker" "they approve there, never in the worker, and the work goes on once they have"
{ build_typed_entry "build fulfilment mode"; build_typed_entry "keep going"; build_relayed_entry "$approval_words"; } > "$transcript"
expect_hook_verdict deny "an approval another session relayed is denied" "$(build_tool_payload Edit "$source_file")"
write_transcript "$approval_words, and then push it"
expect_hook_verdict deny "approval words that are a piece of a longer message are denied" "$(build_tool_payload Edit "$source_file")"
write_transcript "keep going"
expect_hook_verdict deny "approval words the person never typed are denied" "$(build_tool_payload Edit "$source_file")"
write_transcript "keep going"
write_plan "build fulfilment mode"
expect_hook_verdict deny "approval words equal to the task message are denied" "$(build_tool_payload Edit "$source_file")"
write_plan "$approval_words"
write_transcript "$approval_words"
expect_hook_verdict deny "no transcript path: the approval cannot be checked" "$(jq -n --arg path "$source_file" --arg cwd "$repo" '{tool_name: "Edit", cwd: $cwd, tool_input: {file_path: $path}}')"
expect_reason "the reason says the transcript cannot be read" "cannot be read"

# A trivial: line never stands in for the approval; a trivial shape still needs steps and a typed approval.
{ printf 'trivial: no new storage, no new unit, no behaviour move: fixes the rounding of one displayed total\nexisting: search: grep -rn "roundTotal" src => 0 hits\nscope: 1 file, the total formatter\n'; } > "$shape_file"
expect_hook_verdict deny "a trivial: line with no approval and no plan is denied" "$(build_tool_payload Edit "$source_file")"
write_plan "$approval_words"
{ printf 'trivial: no new storage, no new unit, no behaviour move: fixes the rounding of one displayed total\n'; cat "$shape_file"; } > "$shape_file.new" && mv "$shape_file.new" "$shape_file"
expect_hook_verdict allow "a trivial shape with a typed approval and a plan passes" "$(build_tool_payload Edit "$source_file")"

# A plan needs every step with a reason, and a path.
write_plan "$approval_words"
grep -v 'step qa' "$shape_file" > "$shape_file.new" && mv "$shape_file.new" "$shape_file"
expect_hook_verdict deny "a shape with a step missing is denied" "$(build_tool_payload Edit "$source_file")"
expect_reason "the reason names the missing step" "step qa: 0 lines"
write_plan "$approval_words"
grep -v '^- step' "$shape_file" > "$shape_file.new" && mv "$shape_file.new" "$shape_file"
expect_hook_verdict deny "a shape with no steps at all is denied" "$(build_tool_payload Edit "$source_file")"
write_plan "$approval_words"
sed 's/ | reason: .*$//' "$shape_file" > "$shape_file.new" && mv "$shape_file.new" "$shape_file"
expect_hook_verdict deny "steps with no reason are denied" "$(build_tool_payload Edit "$source_file")"
write_plan "$approval_words"
grep -v '^- path' "$shape_file" > "$shape_file.new" && mv "$shape_file.new" "$shape_file"
expect_hook_verdict deny "a plan with no path is denied" "$(build_tool_payload Edit "$source_file")"
write_plan ""
expect_hook_verdict deny "a plan with no approval line is denied" "$(build_tool_payload Edit "$source_file")"
write_plan "$approval_words"
sed 's/^- \[x\] §SH17/- [ ] §SH17/' "$shape_file" > "$shape_file.new" && mv "$shape_file.new" "$shape_file"
expect_hook_verdict deny "an approval line that is not ticked is denied" "$(build_tool_payload Edit "$source_file")"
write_plan '' ; printf -- '- [x] §SH17 approval: ""\n' >> "$shape_file"
expect_hook_verdict deny "an approval line with empty quotes is denied" "$(build_tool_payload Edit "$source_file")"

# Growth voids the approval: a file outside the approved paths blocks edits again until a new typed approval.
write_plan "$approval_words" app/ spec/
write_transcript "$approval_words"
expect_hook_verdict deny "a target outside the approved paths is growth: denied" "$(build_tool_payload Edit "$repo/lib/pricing.ts")"
expect_reason "the reason says the plan has grown" "the plan has grown: lib/pricing.ts"
expect_hook_verdict allow "a target inside the approved paths still passes" "$(build_tool_payload Edit "$repo/spec/orders_spec.rb")"
mkdir -p "$repo/lib"
printf 'x\n' > "$repo/lib/pricing.ts"
expect_hook_verdict deny "a file already changed outside the paths denies an edit inside them" "$(build_tool_payload Edit "$source_file")"
expect_reason "the reason names the changed file" "lib/pricing.ts is outside the approved paths"
new_words="yes, add lib/ to the plan"
write_plan "$new_words" app/ spec/ lib/
expect_hook_verdict deny "new paths with the old approval words still on a new line the person never typed are denied" "$(build_tool_payload Edit "$source_file")"
write_transcript "$approval_words" "$new_words"
expect_hook_verdict allow "a new typed approval of the grown plan unblocks edits" "$(build_tool_payload Edit "$source_file")"
rm -rf "${repo:?}/lib"

# Another branch's shape file does not apply.
write_plan "$approval_words"
write_transcript "$approval_words"
git -C "$repo" checkout -q -b other
expect_hook_verdict deny "another branch's shape file does not apply" "$(build_tool_payload Edit "$source_file")"
git -C "$repo" checkout -q feature/fulfilment-mode

# Without kc-handbook's shell reader only Bash goes unread: Edit and Write stay held.
mkdir -p "$work_dir/lone/plugins"
cp -R "$plugin_dir" "$work_dir/lone/plugins/kc-engineer"
installed_hook=$hook
hook="$work_dir/lone/plugins/kc-engineer/hooks/guard-shape.sh"
rm -f "$shape_file"
expect_hook_verdict deny "no kc-handbook: Edit of a source file is still denied" "$(build_tool_payload Edit "$source_file")"
expect_hook_verdict allow "no kc-handbook: a shell write goes unread" "$(build_bash_payload 'echo x > app/orders/fulfilment.ts')"
# Without kc-process the approval line is judged by its format only.
write_plan "$approval_words"
write_transcript "something else"
expect_hook_verdict allow "no kc-process: a ticked approval line passes (its words cannot be checked)" "$(build_tool_payload Edit "$source_file")"
hook=$installed_hook
expect_hook_verdict deny "with kc-process the same untyped approval is denied" "$(build_tool_payload Edit "$source_file")"
write_transcript "$approval_words"

# Shell and REPL writes to any file in the checkout are read.
rm -f "$shape_file"
expect_hook_verdict deny "a redirect into a source file is denied" "$(build_bash_payload 'echo x > app/orders/fulfilment.ts')"
expect_hook_verdict deny "a redirect into a Markdown file is denied" "$(build_bash_payload 'echo x > docs/guide.md')"
expect_hook_verdict deny "an append is denied" "$(build_bash_payload 'echo x >> app/orders/fulfilment.ts')"
expect_hook_verdict deny "tee is denied" "$(build_bash_payload 'echo x | tee -a app/orders/fulfilment.ts')"
expect_hook_verdict allow "sed -i with an empty suffix on a file outside the checkout passes" "$(build_bash_payload "sed -i '' 's/a b/c/' $work_dir/notes.md")"
expect_hook_verdict allow "a redirect to a variable the command sets outside the checkout passes" "$(build_bash_payload "F=$work_dir/notes.md; echo x > \"\$F\"")"
expect_hook_verdict deny "sed -i with an empty suffix on a project file is denied" "$(build_bash_payload "sed -i '' 's/a b/c/' app/orders/fulfilment.ts")"
expect_hook_verdict deny "a redirect to a variable holding a project file is denied" "$(build_bash_payload "F=app/orders/fulfilment.ts; echo x > \"\$F\"")"
# shellcheck disable=SC2016 # the unexpanded variable is the input under test
expect_hook_verdict allow "a redirect to a variable nobody set is not held: the path cannot be read" "$(build_bash_payload 'echo x > "$F"')"
# shellcheck disable=SC2016 # the unexpanded substitution is the input under test
expect_hook_verdict allow "a redirect to a path holding a substitution is not held" "$(build_bash_payload 'echo x > app/orders/$(date +%F).ts')"
expect_hook_verdict allow "a flag taken for a path is not held" "$(build_bash_payload 'echo x > -0pi')"
expect_hook_verdict deny "sed -i is denied" "$(build_bash_payload "sed -i 's/a/b/' app/orders/fulfilment.ts")"
# shellcheck disable=SC2016 # the dollar in the file name is the input under test
expect_hook_verdict deny "an Edit of a file name holding a dollar is denied" "$(build_tool_payload Edit "$repo/app/\$id.tsx")"
expect_hook_verdict deny "cp onto a file is denied" "$(build_bash_payload 'cp /tmp/draft app/orders/fulfilment.ts')"
expect_hook_verdict deny "mv onto a file is denied" "$(build_bash_payload 'mv /tmp/draft.js app/orders/fulfilment.js')"
expect_hook_verdict deny "a chained write is denied" "$(build_bash_payload 'git status && echo x > app/orders/fulfilment.ts')"
expect_hook_verdict deny "a leading cd names the checkout" "$(build_bash_payload "cd $repo && echo x > app/orders/fulfilment.ts" "$work_dir")"
expect_hook_verdict deny "install onto a file is denied" "$(build_bash_payload 'install -m 644 /tmp/draft app/orders/fulfilment.ts')"
expect_hook_verdict deny "a REPL write( is denied" "$(build_repl_payload "await write('$repo/app/orders/fulfilment.ts', 'x')")"
expect_hook_verdict deny "a REPL edit( of a Markdown file is denied" "$(build_repl_payload "await edit('docs/guide.md', 'a', 'b')")"
expect_hook_verdict allow "a quoted > argument (a read) passes" "$(build_bash_payload "grep '>' app/orders/fulfilment.ts")"
expect_hook_verdict allow "a > inside a commit message passes" "$(build_bash_payload 'git commit -m "orders > fulfilment.ts"')"
expect_hook_verdict allow "a redirect to a log outside the checkout passes" "$(build_bash_payload 'npm test > /tmp/out.log 2>&1')"
expect_hook_verdict allow "sed -n on a source file (a read) passes" "$(build_bash_payload "sed -n '1,5p' app/orders/fulfilment.ts")"
expect_hook_verdict allow "cp from a source file passes" "$(build_bash_payload 'cp app/orders/fulfilment.ts /tmp/copy.txt')"
expect_hook_verdict allow "a REPL read of a source file passes" "$(build_repl_payload "await file('app/orders/fulfilment.ts').text()")"
saved_home=$HOME
HOME=$work_dir
expect_hook_verdict deny "a home-relative path inside a checkout is denied" "$(build_bash_payload 'echo x > ~/shop/app/orders/fulfilment.ts')"
expect_hook_verdict deny "a leading cd to a home-relative checkout is denied" "$(build_bash_payload 'cd ~/shop && echo x > app/orders/fulfilment.ts' /)"
HOME=$saved_home

# A look-back (a lesson* branch) is held by its own approval, in its ledger folder.
write_plan "$approval_words"
write_transcript "$approval_words"
git -C "$repo" checkout -q -b lesson-rounding
lesson_shape="$repo/.git/kc-shape/lesson-rounding.md"
cp "$shape_file" "$lesson_shape"
ledger_dir="$repo/.git/kc-ledger/lesson-rounding"
mkdir -p "$ledger_dir"
readme="$repo/README.md"
expect_hook_verdict deny "a look-back with no ledger file: an edit is denied, prose included" "$(build_tool_payload Edit "$readme")"
expect_reason "the reason says the look-back is not approved" "the person has not approved the look-back"
expect_reason "the look-back reason says a worker's person approves in their own session" "they approve there, never in the worker, and the work goes on once they have"
expect_hook_verdict deny "§LB10 a look-back: a shape approval typed by the person does not open it" "$(build_tool_payload Edit "$source_file")"
expect_hook_verdict allow "a look-back: the ledger folder's own files are never held" "$(build_tool_payload Write "$ledger_dir/lookback-feedback.tsv")"
printf 'F1\tnot-feedback\tthe task\n' > "$ledger_dir/lookback-feedback.tsv"
expect_hook_verdict deny "a look-back whose ledger has no approved line is denied" "$(build_tool_payload Edit "$readme")"
printf 'approved\t%s\n' "$approval_words" > "$ledger_dir/lookback-feedback.tsv"
expect_hook_verdict deny "a look-back whose approved line holds shape words (typed, but not the look-back) is denied" "$(build_tool_payload Edit "$readme")"
expect_reason "the reason says the words do not name the look-back" "does not name the look-back"
printf 'approved\tapprove the look-back\n' > "$ledger_dir/lookback-feedback.tsv"
expect_hook_verdict deny "a look-back approval the person never typed is denied" "$(build_tool_payload Edit "$readme")"
write_transcript "$approval_words" "approve the look-back"
expect_hook_verdict allow "a look-back approved in the person's typed words: a prose edit passes" "$(build_tool_payload Edit "$readme")"
expect_hook_verdict allow "a look-back approved: a source edit passes" "$(build_tool_payload Edit "$source_file")"
expect_hook_verdict allow "a look-back approved: a shell write passes" "$(build_bash_payload 'echo x > README.md')"
KC_LEDGER_DIR="$work_dir/no-ledger" expect_hook_verdict deny "the ledger is read where KC_LEDGER_DIR says (scripts/lib/ledger-dir.sh)" "$(build_tool_payload Edit "$readme")"
{ build_typed_entry "start"; build_typed_entry "keep going"; build_relayed_entry "approve the look-back"; } > "$transcript"
expect_hook_verdict deny "a look-back approval a peer session relayed is denied" "$(build_tool_payload Edit "$readme")"
# Look-back words never open a task: on a task branch the ledger file does not matter.
git -C "$repo" checkout -q feature/fulfilment-mode
mkdir -p "$repo/.git/kc-ledger/feature-fulfilment-mode"
rm -f "$shape_file"
write_transcript "approve the look-back"
printf 'approved\tapprove the look-back\n' > "$repo/.git/kc-ledger/feature-fulfilment-mode/lookback-feedback.tsv"
git -C "$repo" checkout -q -b feature/other
expect_hook_verdict deny "a task branch with no approved plan stays blocked whatever a ledger file says" "$(build_tool_payload Edit "$source_file")"
git -C "$repo" checkout -q feature/fulfilment-mode

# Never denied: default branch, detached head, origin/HEAD's branch.
git -C "$repo" checkout -q main
expect_hook_verdict allow "the default branch is never blocked" "$(build_tool_payload Edit "$source_file")"
git -C "$repo" checkout -q --detach
expect_hook_verdict allow "a detached head is never blocked" "$(build_tool_payload Edit "$source_file")"
git -C "$repo" update-ref refs/remotes/origin/release HEAD
git -C "$repo" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/release
git -C "$repo" checkout -q -b release
expect_hook_verdict allow "a default branch named by origin/HEAD is never blocked" "$(build_tool_payload Edit "$source_file")"
git -C "$repo" symbolic-ref --delete refs/remotes/origin/HEAD
expect_hook_verdict deny "the same branch is blocked once origin/HEAD no longer names it" "$(build_tool_payload Edit "$source_file")"

# --- the backstop (L15): the guard reads command text, never what a script it starts writes. At the end of each agent
# turn (Stop) a held branch's worktree is compared with HEAD; any change is reported once, with its files.
git -C "$repo" checkout -q -b stop-check
shape_file="$repo/.git/kc-shape/stop-check.md"
mkdir -p "$(dirname "$shape_file")"
build_stop_payload() { jq -n --arg cwd "$repo" --arg transcript "$transcript" --argjson active "${1:-false}" '{hook_event_name: "Stop", cwd: $cwd, transcript_path: $transcript, stop_hook_active: $active}'; }
# expect_stop <allow|block> <label> [<stop_hook_active>]
expect_stop() {
  local expectation=$1 label=$2 output verdict="allow"
  output=$(build_stop_payload "${3:-false}" | bash "$hook" 2>&1)
  last_stop_output=$output
  if printf '%s' "$output" | grep -q '"decision":"block"' && printf '%s' "$output" | jq -e . > /dev/null 2>&1; then verdict=block
  elif [ -n "$output" ]; then verdict="unexpected: $output"; fi
  if [ "$verdict" = "$expectation" ]; then echo "ok   $label"; passes=$((passes + 1)); else echo "FAIL $label (expected $expectation, got $verdict)"; failures=$((failures + 1)); fi
}
expect_contains() { case "$3" in *"$2"*) echo "ok   $1"; passes=$((passes + 1)) ;; *) echo "FAIL $1 (no \"$2\" in: $3)"; failures=$((failures + 1)) ;; esac; }
write_transcript
expect_hook_verdict deny "a refusal says other routes are caught" "$(build_tool_payload Edit "$repo/app/orders/x.rb")"
expect_contains "the refusal's wording" "Don't work around this. Any other route is caught." "$(printf '%s' "$(build_tool_payload Edit "$repo/app/orders/x.rb")" | bash "$hook")"
expect_stop allow "stop: a clean worktree on an unapproved branch passes"
printf 'puts 1\n' > "$repo/app/orders/sneaky.rb"
expect_stop allow "stop: a stop already continuing from a stop hook is never blocked again" true
expect_stop block "stop: a file a script wrote on a branch with no approved plan blocks the stop"
expect_contains "stop: the block lists the file" "app/orders/sneaky.rb" "$last_stop_output"
expect_contains "stop: the block tells the agent to explain to the person" "Tell the person how each file changed" "$last_stop_output"
expect_contains "stop: the block says other routes are caught" "Don't work around this. Any other route is caught." "$last_stop_output"
expect_contains "stop: the block says a worker's person approves in their own session" "they approve there, never in the worker, and the work goes on once they have" "$last_stop_output"
expect_stop allow "stop: the same content is reported once"
printf 'puts 2\n' > "$repo/app/orders/second.rb"
expect_stop block "stop: a further change is reported again"
write_plan
write_transcript "$approval_words"
printf 'puts 3\n' > "$repo/app/orders/third.rb"
expect_stop allow "stop: an edit after approval, inside the approved paths, passes"
printf 'notes\n' > "$repo/docs.md"
expect_stop block "stop: a change outside the approved paths blocks the stop (the plan grew)"
rm "$repo/docs.md" "$repo/app/orders/"*.rb
rm -f "$shape_file"
mkdir -p "$repo/plugins/p/.claude-plugin"
printf '{"version": "1.0.1"}\n' > "$repo/plugins/p/.claude-plugin/plugin.json"
expect_stop allow "stop: the commit step's own version bump is not a stray change"
rm -r "$repo/plugins"
write_transcript
printf 'puts 4\n' > "$repo/app/orders/fourth.rb"
git -C "$repo" checkout -q main
expect_stop allow "stop: the default branch is never held"
git -C "$repo" checkout -q stop-check
unapproved_output=$(bash "$hook" unapproved "$repo" "$transcript" 2>&1) && unapproved_status=0 || unapproved_status=$?
expect_eq_status() { if [ "$2" = "$3" ]; then echo "ok   $1"; passes=$((passes + 1)); else echo "FAIL $1 (expected $2, got $3)"; failures=$((failures + 1)); fi; }
expect_eq_status "unapproved: a branch with no approved plan fails" 1 "$unapproved_status"
expect_contains "unapproved: and says why" "no shape file" "$unapproved_output"
write_plan
write_transcript "$approval_words"
bash "$hook" unapproved "$repo" "$transcript" > /dev/null 2>&1 && unapproved_status=0 || unapproved_status=$?
expect_eq_status "unapproved: an approved plan passes" 0 "$unapproved_status"
rm "$repo/app/orders/fourth.rb"
rm -f "$shape_file"
stop_hooks=$(jq -r '[.hooks.Stop[]?.hooks[].command | select(endswith("guard-shape.sh\""))] | length' "$plugin_dir/hooks/hooks.json")
expect_eq_status "hooks.json registers guard-shape.sh as a Stop hook" 1 "$stop_hooks"

# The registration: every tool the guard reads must match the hook's matcher.
hooks_json="$plugin_dir/hooks/hooks.json"
matcher=$(jq -r '.hooks.PreToolUse[] | select(any(.hooks[]; .command | endswith("guard-shape.sh\""))) | .matcher' "$hooks_json")
for tool in Edit Write MultiEdit Bash REPL; do
  if [[ "$tool" =~ ^($matcher)$ ]]; then
    echo "ok   hooks.json registers guard-shape.sh for $tool"; passes=$((passes + 1))
  else
    echo "FAIL hooks.json does not register guard-shape.sh for $tool (matcher: $matcher)"; failures=$((failures + 1))
  fi
done
[ -f "$skill" ] || { echo "FAIL the skill is missing"; failures=$((failures + 1)); }

echo "$passes passed, $failures failed"
[ "$failures" -eq 0 ]

#!/usr/bin/env bash
# shellcheck disable=SC2016  # the REPL scripts hold JavaScript backtick templates, not shell expansions
# Tests scripts/guard-batched-wait.sh: a Bash or REPL call that starts two CI watches, or one with a
# timeout over 10 minutes, is denied, and so is any other wait over 10 minutes; a single watch with a short timeout, a
# background command and text that only names a watch pass.
# Holds kc-process:delegate §D1.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=../../kc-reviewer/tests/lib/harness.sh
. "$tests_dir/../../kc-reviewer/tests/lib/harness.sh"
guard="$(dirname "$tests_dir")/scripts/guard-batched-wait.sh"
require_jq

# Runs the guard on a <tool> call with <script> and an optional <timeout> parameter; prints deny or allow.
run_call() {
  local tool=$1 script=$2 timeout=${3:-} output
  output=$(jq -cn --arg tool "$tool" --arg script "$script" --arg timeout "$timeout" '
    {hook_event_name: "PreToolUse", tool_name: $tool,
     tool_input: ({(if $tool == "REPL" then "code" else "command" end): $script} + (if $timeout == "" then {} else {timeout: ($timeout | tonumber)} end))}' | bash "$guard")
  printf '%s' "$output" > "$work_dir/last-output"
  if grep -q '"permissionDecision":"deny"' <<< "$output"; then echo deny; else echo allow; fi
}

expect_eq "§D1: one watch with no timeout set is allowed" allow "$(run_call Bash 'gh pr checks 140 --watch')"
expect_eq "§D1: one watch with a short timeout is allowed" allow "$(run_call Bash 'gh pr checks 140 --watch' 120000)"
expect_eq "§D1: a run watch at the limit is allowed" allow "$(run_call Bash 'gh run watch 123' 600000)"
expect_eq "§D1: two watches chained are denied" deny "$(run_call Bash 'gh pr checks 140 --watch && gh pr checks 141 --watch')"
expect_contains "the denial says to poll each result on its own" "Poll each result on its own with a short timeout" "$(cat "$work_dir/last-output")"
expect_eq "a pr watch and a run watch together are denied" deny "$(run_call Bash 'gh pr checks 140 --watch; gh run watch 123')"
expect_eq "two watches in Promise.all are denied" deny "$(run_call REPL 'await Promise.all([$`gh pr checks 140 --watch`, $`gh pr checks 141 --watch`])')"
expect_eq "one watch in a REPL script with a short timeout is allowed" allow "$(run_call REPL 'await $`gh pr checks 140 --watch`.timeout(120000)')"
expect_eq "a watch past 10 minutes by the call's timeout is denied" deny "$(run_call Bash 'gh pr checks 140 --watch' 1500000)"
expect_contains "the denial names the long timeout" "over 10 minutes" "$(cat "$work_dir/last-output")"
expect_eq "a watch past 10 minutes by .timeout(n) is denied" deny "$(run_call REPL 'await $`gh run watch 123`.timeout(1_500_000)')"
expect_eq "a REPL watch with a call timeout past 10 minutes is denied" deny "$(run_call REPL 'await $`gh run watch 123`' 900000)"
expect_eq "two checks without --watch are allowed" allow "$(run_call Bash 'gh pr checks 140 && gh pr checks 141')"
expect_eq "§D1: a test suite that can wait 25 minutes is denied" deny "$(run_call Bash 'bundle exec rspec' 1500000)"
expect_contains "§D1: the denial says to report without being asked" "without being asked" "$(cat "$work_dir/last-output")"
expect_eq "§D1: so is a build by .timeout(n)" deny "$(run_call REPL 'await $`make dist`.timeout(900000)')"
expect_eq "§D1: a long sleep" deny "$(run_call Bash 'sleep 1200 && cat worker.log')"
expect_eq "§D1: a sleep in minutes" deny "$(run_call Bash 'sleep 20m')"
expect_eq "§D1: a sleep in hours" deny "$(run_call Bash 'sleep 1h')"
expect_eq "§D1: a sleep inside a loop" deny "$(run_call Bash 'while true; do sleep 900; done')"
expect_eq "§D1: a timeout with its own options" deny "$(run_call Bash 'timeout -k 5 1800 make dist')"
expect_eq "§D1: a sleep a shell is handed" deny "$(run_call Bash 'bash -c "sleep 900"')"
for option in 'npx playwright test --timeout 60000' 'npm config set fetch-timeout 60000' 'curl --connect-timeout 700 https://shop.test'; do
  expect_eq "§D1: an option named timeout is not a wait: $option" allow "$(run_call Bash "$option")"
done
expect_eq "§D1: a sleep in a REPL script" deny "$(run_call REPL 'await sleep(900_000)')"
expect_eq "§D1: the timeout command" deny "$(run_call Bash 'timeout 1800 ./import-orders.sh')"
expect_eq "§D1: a short sleep is allowed" allow "$(run_call Bash 'sleep 30 && cat worker.log')"
expect_eq "§D1: a long command in the background is allowed" "" "$(printf '{"tool_name":"Bash","tool_input":{"command":"make dist","timeout":1500000,"run_in_background":true}}' | bash "$guard")"

# What a call only names is not what it runs.
named_watches=$(for run_id in 1 2; do printf 'gh run watch %s; ' "$run_id"; done)
expect_eq "two watches named in printed text are not watches" allow "$(run_call Bash "echo '$(tr -d ';' <<< "$named_watches")' > notes.txt")"
expect_eq "nor in a file a command writes" allow "$(run_call Bash "$(printf 'cat > notes.txt <<EOF\n%s\nEOF' "$named_watches")")"
expect_eq "nor in a file a REPL script writes" allow "$(run_call REPL "await write('notes.md', '$named_watches sleep 1200')")"
expect_eq "two watches in text a shell runs are watches" deny "$(run_call Bash "echo '$(tr -d ';' <<< "$named_watches")' | bash")"
expect_eq "so are two in a script a shell reads" deny "$(run_call Bash "$(printf 'bash <<EOF\n%s\nEOF' "$named_watches")")"
expect_eq "and two in one REPL command" deny "$(run_call REPL "await \$\`$named_watches\`")"
expect_eq "two started from variables are watches" deny "$(run_call REPL "const watches = '$named_watches'.split(';'); await Promise.all(watches.map(watch => \$(watch)))")"
expect_eq "two test runs in one script are untouched" allow "$(run_call REPL 'await Promise.all([$`npm test`, $`cargo test`])')"
# The guard runs before every call, so a long command that waits on nothing costs it almost nothing.
long_command=$(printf 'python3 - <<EOF\n'; seq -f 'total = total + %g' 400; echo EOF)
started=$SECONDS
expect_eq "a long command is allowed" allow "$(run_call Bash "$long_command")"
expect_eq "and read in under 3 seconds" yes "$([ $((SECONDS - started)) -lt 3 ] && echo yes || echo no)"
expect_eq "an empty payload prints nothing" "" "$(printf '{}' | bash "$guard")"

finish

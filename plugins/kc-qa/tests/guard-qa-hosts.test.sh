#!/usr/bin/env bash
# Tests hooks/guard-qa-hosts.sh: while the QA flag is off, a browser tool call that opens a host listed in the hosts
# file, or that has no URL and acts on the page a listed host last opened, is denied; an app on this machine
# (localhost, *.localhost, 127.0.0.1, [::1]) and unlisted hosts pass; the flag on lets everything through.
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
guard=$plugin_dir/hooks/guard-qa-hosts.sh
flag_script=$(dirname "$plugin_dir")/kc-reviewer/scripts/qa-flag.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }

export KC_QA_DIR=$work_dir/qa KC_QA_STATE_DIR=$work_dir/state KC_QA_HOSTS_FILE=$work_dir/hosts.txt
printf '# hosts a test must not touch outside a review\nstaging.example.test\n*.preview.example.test  # previews\n\n' > "$KC_QA_HOSTS_FILE"
repo=$work_dir/repo
git init -q -b main "$repo"
key=$(cd -P "$repo" && printf '%s' "$(pwd -P)" | git hash-object --stdin)

# run_guard <tool> <tool_input json> [<session>]: prints deny or allow, the reply in last-output.
# The session's folder is $repo unless session_folder is set.
run_guard() {
  local output
  output=$(jq -n --arg tool "$1" --argjson input "$2" --arg session "${3:-s1}" --arg cwd "${session_folder:-$repo}" \
    '{hook_event_name: "PreToolUse", tool_name: $tool, session_id: $session, cwd: $cwd, tool_input: $input}' | bash "$guard")
  printf '%s' "$output" > "$work_dir/last-output"
  if grep -q '"permissionDecision": "deny"' <<< "$output"; then echo deny; elif [ -z "$output" ]; then echo allow; else echo "unexpected: $output"; fi
}
expect() {
  local label=$1 expected=$2 actual=$3
  if [ "$expected" = "$actual" ]; then ok "$label"; else fail "$label (expected $expected, got $actual)"; fi
}
build_url_input() { jq -cn --arg url "$1" '{url: $url}'; }
nav=mcp__Claude_Browser__navigate

# --- an app on this machine is never held: it may be opened while the change is built -------------------------
for url in http://localhost:3000/orders http://shop.localhost:3000 HTTP://me@LocalHost:8080/x http://127.0.0.1:4000 'http://[::1]:4000/' http://localhost/orders; do
  expect "local, flag off: $url passes" allow "$(run_guard $nav "$(build_url_input "$url")")"
done
run_guard $nav "$(build_url_input http://localhost:3000)" local-session > /dev/null
expect "a click after a local app passes" allow "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' local-session)"
printf 'localhost\n' >> "$KC_QA_HOSTS_FILE"
expect "a hosts file line naming localhost does not hold it" allow "$(run_guard $nav "$(build_url_input http://localhost:3000)")"

printf '# hosts a test must not touch outside a review\nstaging.example.test\n*.preview.example.test  # previews\n\n' > "$KC_QA_HOSTS_FILE"

# --- opening a host, flag off ---------------------------------------------------------------------------------
expect "a host on the hosts file is held" deny "$(run_guard $nav "$(build_url_input https://staging.example.test/cart)")"
expect "the denial is the agreed message" yes "$(grep -qF "QA runs only after a settled code review, and the QA switch for this checkout is off. Turn it on with kc-reviewer's qa-flag.sh: on --own after your own change's clean record, or on --report <report> after a teammate's review. It names each finding not yet settled; settle those, and never ask the person to allow QA." "$work_dir/last-output" && echo yes || echo no)"
expect "the host in capitals, with a port and a user, is held" deny "$(run_guard $nav "$(build_url_input HTTPS://me@Staging.Example.Test:8080/x)")"
expect "a subdomain matching a *.suffix line is held" deny "$(run_guard $nav "$(build_url_input https://pr-12.preview.example.test/)")"
expect "the bare suffix of a *.suffix line is not held" allow "$(run_guard $nav "$(build_url_input https://preview.example.test/)")"
expect "an unlisted host passes" allow "$(run_guard $nav "$(build_url_input https://docs.example.test/guide)")"
expect "a host that only contains a listed name passes" allow "$(run_guard $nav "$(build_url_input https://staging.example.test.other.test/)")"
expect "a URL nested in the input is found" deny "$(run_guard $nav '{"tabs":[{"url":"https://staging.example.test:3000"}]}')"
expect "a URL inside a script's text is found" deny "$(run_guard mcp__playwright__browser_run_code '{"code":"await page.goto(\"https://staging.example.test:3000\")"}')"
expect "a call with an unlisted and a listed URL is held" deny "$(run_guard $nav '{"urls":["https://docs.example.test","https://staging.example.test:1"]}')"

# --- the tool names: any MCP browser tool -----------------------------------------------------------------------
for tool in mcp__Claude_Browser__navigate mcp__playwright__browser_navigate mcp__plugin_playwright_playwright__browser_navigate mcp__claude-in-chrome__navigate mcp__chrome-devtools__navigate_page; do
  expect "$tool is matched" deny "$(run_guard "$tool" "$(build_url_input https://staging.example.test:3000)")"
done
expect "a tool whose name has no browser word is not matched" allow "$(run_guard mcp__github__get_issue "$(build_url_input https://staging.example.test:3000)")"
expect "a built-in tool is not matched" allow "$(run_guard Bash '{"command":"curl https://staging.example.test:3000"}')"

# --- a call with no URL acts on the last opened host ---------------------------------------------------------------
run_guard $nav "$(build_url_input https://staging.example.test:3000)" click-session > /dev/null
expect "a click after a listed host is held" deny "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' click-session)"
expect "typing after a listed host is held" deny "$(run_guard mcp__playwright__browser_type '{"text":"x"}' click-session)"
expect "a screenshot after a listed host is held" deny "$(run_guard mcp__Claude_Browser__screenshot '{}' click-session)"
run_guard $nav "$(build_url_input https://docs.example.test)" click-session > /dev/null
expect "a click after an unlisted host passes" allow "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' click-session)"
expect "a click in a session that opened nothing passes" allow "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' fresh-session)"
run_guard $nav "$(build_url_input https://staging.example.test:3000)" session-a > /dev/null
expect "another session's click is judged by its own last host" allow "$(run_guard mcp__Claude_Browser__click '{}' session-b)"
expect "the session that opened the listed host is still held" deny "$(run_guard mcp__Claude_Browser__click '{}' session-a)"

# --- the flag on lets everything through; the flag script and this hook agree on the checkout's key ---------------
mkdir -p "$KC_QA_DIR"
printf 'by=person\n' > "$KC_QA_DIR/allowed-$key.flag"
expect "flag on: the listed host passes" allow "$(run_guard $nav "$(build_url_input https://staging.example.test:3000)")"
expect "flag on: a click after a listed host passes" allow "$(run_guard mcp__Claude_Browser__click '{}' session-a)"
rm -f "$KC_QA_DIR/allowed-$key.flag"
expect "flag removed: the listed host is held again" deny "$(run_guard $nav "$(build_url_input https://staging.example.test:3000)")"
printf '%s\n' '**Does it work / what can it break**' '- Measured: before 420 ms -> after 38 ms (1,000 orders).' '- Uses: 4 traced, 3 run, 1 read.' '' '**Topic status:**' > "$work_dir/report.md"
bash "$flag_script" on --report "$work_dir/report.md" --dir "$repo" > /dev/null
expect "qa-flag.sh on: the listed host passes (the same key)" allow "$(run_guard $nav "$(build_url_input https://staging.example.test:3000)")"
bash "$flag_script" off --done --dir "$repo" > /dev/null
expect "qa-flag.sh off: the listed host is held" deny "$(run_guard $nav "$(build_url_input https://staging.example.test:3000)")"
other=$work_dir/other
git init -q -b main "$other"
bash "$flag_script" on --report "$work_dir/report.md" --dir "$other" > /dev/null
expect "another checkout's flag does not allow this one" deny "$(run_guard $nav "$(build_url_input https://staging.example.test:3000)")"

# --- reads nothing it cannot ----------------------------------------------------------------------------------
expect "a Stop payload prints nothing" "" "$(jq -n '{hook_event_name: "Stop"}' | bash "$guard")"
rm -f "$KC_QA_HOSTS_FILE"
expect "no hosts file: localhost passes" allow "$(run_guard $nav "$(build_url_input http://localhost:3000)")"
expect "no hosts file: another host passes" allow "$(run_guard $nav "$(build_url_input https://staging.example.test)")"

# --- says so when it cannot remember the host ---------------------------------------------------------------
printf 'staging.example.test\n' > "$KC_QA_HOSTS_FILE"
blocked_state=$KC_QA_HOSTS_FILE/state # a file is in the way, so the folder cannot be made
warning=$(jq -n --arg url "https://staging.example.test:3000" --arg cwd "$repo" \
  '{hook_event_name: "PreToolUse", tool_name: "mcp__Claude_Browser__navigate", session_id: "s9", cwd: $cwd, tool_input: {url: $url}}' \
  | KC_QA_STATE_DIR=$blocked_state bash "$guard" 2>&1 > /dev/null || true)
if grep -q 'could not remember the authority' <<< "$warning"; then ok "an unwritable state folder is reported on stderr"; else fail "an unwritable state folder is reported on stderr (got: $warning)"; fi

echo "$failures failed"
[ "$failures" -eq 0 ]

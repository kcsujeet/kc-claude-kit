#!/usr/bin/env bash
# Tests hooks/guard-qa-hosts.sh: while the QA flag is off, a browser tool call that opens a listed host (localhost,
# *.localhost, the lines of the hosts file), or that has no URL and acts on the page a listed host last opened, is
# denied; unlisted hosts pass; the flag on lets everything through.
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
guard=$plugin_dir/hooks/guard-qa-hosts.sh
flag_script=$(dirname "$plugin_dir")/kc-reviewer/scripts/qa-flag.sh
work_dir=$(mktemp -d)
server_pids=""
trap 'kill $server_pids 2>/dev/null || true; rm -rf "$work_dir"' EXIT
failures=0
fail() { echo "FAIL $1"; failures=$((failures + 1)); }
ok() { echo "ok   $1"; }

# lsof and ps are stubs first on PATH (as in kc-process's guard-push-lint.test.sh), answering from the served table:
# served/<port> holds the folder serving the port (no file: nothing listens), served/<port>.command its command line.
# The stub's process id is the port itself.
real_path=$PATH
mkdir -p "$work_dir/served" "$work_dir/bin"
cat > "$work_dir/bin/lsof" <<'STUB'
#!/usr/bin/env bash
served=$(dirname "$0")/../served
for argument in "$@"; do
  case "$argument" in
    -iTCP:*) port=${argument#-iTCP:} ;;
    -t) pid_query=yes ;;
  esac
done
if [ -n "${pid_query:-}" ]; then
  # <port>.pids lists every listener when there is more than one (one per address); else the port is its one pid
  if [ -f "$served/$port.pids" ]; then cat "$served/$port.pids"; elif [ -f "$served/$port" ]; then echo "$port"; fi
  exit 0
fi
while [ $# -gt 0 ]; do [ "$1" = -p ] && pid=$2; shift; done
printf 'p%s\nfcwd\nn%s\n' "$pid" "$(cat "$served/$pid" 2>/dev/null)"
STUB
cat > "$work_dir/bin/ps" <<'STUB'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do [ "$1" = -p ] && pid=$2; shift; done
cat "$(dirname "$0")/../served/$pid.command" 2>/dev/null || echo "node server.js"
STUB
chmod +x "$work_dir/bin/lsof" "$work_dir/bin/ps"
export PATH=$work_dir/bin:$PATH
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

# --- opening a host, flag off ---------------------------------------------------------------------------------
expect "localhost is held" deny "$(run_guard $nav "$(build_url_input http://localhost:3000/orders)")"
expect "the denial is the agreed message" yes "$(grep -qF "QA runs only after a settled code review, and the QA switch for this checkout is off. Turn it on with kc-reviewer's qa-flag.sh: on --own after your own change's clean record, or on --report <report> after a teammate's review. It names each finding not yet settled; settle those, and never ask the person to allow QA." "$work_dir/last-output" && echo yes || echo no)"
expect "a *.localhost host is held" deny "$(run_guard $nav "$(build_url_input http://shop.localhost:3000)")"
expect "the host in capitals, with a port and a user, is held" deny "$(run_guard $nav "$(build_url_input HTTP://me@LocalHost:8080/x)")"
expect "a host on the hosts file is held" deny "$(run_guard $nav "$(build_url_input https://staging.example.test/cart)")"
expect "a subdomain matching a *.suffix line is held" deny "$(run_guard $nav "$(build_url_input https://pr-12.preview.example.test/)")"
expect "the bare suffix of a *.suffix line is not held" allow "$(run_guard $nav "$(build_url_input https://preview.example.test/)")"
expect "an unlisted host passes" allow "$(run_guard $nav "$(build_url_input https://docs.example.test/guide)")"
expect "a host that only contains a listed name passes" allow "$(run_guard $nav "$(build_url_input https://staging.example.test.other.test/)")"
expect "a URL nested in the input is found" deny "$(run_guard $nav '{"tabs":[{"url":"http://localhost:3000"}]}')"
expect "a URL inside a script's text is found" deny "$(run_guard mcp__playwright__browser_run_code '{"code":"await page.goto(\"http://localhost:3000\")"}')"
expect "a call with an unlisted and a listed URL is held" deny "$(run_guard $nav '{"urls":["https://docs.example.test","http://localhost:1"]}')"

# --- the tool names: any MCP browser tool -----------------------------------------------------------------------
for tool in mcp__Claude_Browser__navigate mcp__playwright__browser_navigate mcp__plugin_playwright_playwright__browser_navigate mcp__claude-in-chrome__navigate mcp__chrome-devtools__navigate_page; do
  expect "$tool is matched" deny "$(run_guard "$tool" "$(build_url_input http://localhost:3000)")"
done
expect "a tool whose name has no browser word is not matched" allow "$(run_guard mcp__github__get_issue "$(build_url_input http://localhost:3000)")"
expect "a built-in tool is not matched" allow "$(run_guard Bash '{"command":"curl http://localhost:3000"}')"

# --- a call with no URL acts on the last opened host ---------------------------------------------------------------
run_guard $nav "$(build_url_input http://localhost:3000)" click-session > /dev/null
expect "a click after a listed host is held" deny "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' click-session)"
expect "typing after a listed host is held" deny "$(run_guard mcp__playwright__browser_type '{"text":"x"}' click-session)"
expect "a screenshot after a listed host is held" deny "$(run_guard mcp__Claude_Browser__screenshot '{}' click-session)"
run_guard $nav "$(build_url_input https://docs.example.test)" click-session > /dev/null
expect "a click after an unlisted host passes" allow "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' click-session)"
expect "a click in a session that opened nothing passes" allow "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' fresh-session)"
run_guard $nav "$(build_url_input http://localhost:3000)" session-a > /dev/null
expect "another session's click is judged by its own last host" allow "$(run_guard mcp__Claude_Browser__click '{}' session-b)"
expect "the session that opened the listed host is still held" deny "$(run_guard mcp__Claude_Browser__click '{}' session-a)"

# --- the flag on lets everything through; the flag script and this hook agree on the checkout's key ---------------
mkdir -p "$KC_QA_DIR"
printf 'by=person\n' > "$KC_QA_DIR/allowed-$key.flag"
expect "flag on: localhost passes" allow "$(run_guard $nav "$(build_url_input http://localhost:3000)")"
expect "flag on: a click after a listed host passes" allow "$(run_guard mcp__Claude_Browser__click '{}' session-a)"
rm -f "$KC_QA_DIR/allowed-$key.flag"
expect "flag removed: localhost is held again" deny "$(run_guard $nav "$(build_url_input http://localhost:3000)")"
printf '%s\n' '**Does it work / what can it break**' '- Measured: before 420 ms -> after 38 ms (1,000 orders).' '- Uses: 4 traced, 3 run, 1 read.' '' '**Topic status:**' > "$work_dir/report.md"
bash "$flag_script" on --report "$work_dir/report.md" --dir "$repo" > /dev/null
expect "qa-flag.sh on: localhost passes (the same key)" allow "$(run_guard $nav "$(build_url_input http://localhost:3000)")"
bash "$flag_script" off --done --dir "$repo" > /dev/null
expect "qa-flag.sh off: localhost is held" deny "$(run_guard $nav "$(build_url_input http://localhost:3000)")"
other=$work_dir/other
git init -q -b main "$other"
bash "$flag_script" on --report "$work_dir/report.md" --dir "$other" > /dev/null
expect "another checkout's flag does not allow this one" deny "$(run_guard $nav "$(build_url_input http://localhost:3000)")"

# --- reproducing on an unchanged checkout is not held: the folder serving the port is judged -------------------
git_in() { git -C "$1" -c user.name=t -c user.email=t@example.test "${@:2}"; }
make_repo() { # make_repo <folder>: a checkout on main with one commit and an ignore rule
  git init -q -b main "$1"
  printf 'node_modules/\n' > "$1/.gitignore"
  printf 'one\n' > "$1/orders.txt"
  git_in "$1" add . && git_in "$1" commit -q -m first
}
serve() { printf '%s' "$2" > "$work_dir/served/$1"; } # serve <port> <folder>
url() { build_url_input "http://localhost:$1/"; }
clean_port=4001 committed_port=4002 dirty_port=4003 untracked_port=4004 ignored_port=4005 plain_port=4006
behind_port=4007 missing_port=4008 subfolder_port=4009 unpushed_port=4010 hidden_port=4011 outside_port=4012
inside_port=4013 relative_port=4014 relative_option_port=4015 two_listeners_port=4016 ignored_cwd_port=4017
ignored_arg_port=4018 dependency_script_port=4019 spaced_outside_port=4020 outside_file_port=4021
two_clean_listeners_port=4022 subfolder_relative_port=4023 idle_port=4999
second_listener_pid=9016 # the second process on two_listeners_port
second_clean_listener_pid=9022 # the second process on two_clean_listeners_port
clean=$work_dir/clean; make_repo "$clean"
committed=$work_dir/committed; make_repo "$committed"
dirty=$work_dir/dirty; make_repo "$dirty"
untracked=$work_dir/untracked; make_repo "$untracked"
ignored=$work_dir/ignored; make_repo "$ignored"
behind=$work_dir/behind; make_repo "$behind"
hidden=$work_dir/hidden; make_repo "$hidden"
plain=$work_dir/plain; mkdir "$plain"
git_in "$committed" switch -q -c fix-orders; printf 'two\n' >> "$committed/orders.txt"; git_in "$committed" commit -qam second
printf 'two\n' >> "$dirty/orders.txt"
printf 'x\n' > "$untracked/notes.txt"
mkdir "$ignored/node_modules"; printf 'x\n' > "$ignored/node_modules/a.js"
git_in "$behind" switch -q -c old; git_in "$behind" switch -q main
printf 'three\n' >> "$behind/orders.txt"; git_in "$behind" commit -qam third; git_in "$behind" switch -q old
mkdir "$clean/sub"
# A clone whose main has a commit origin does not: origin/main is the base, so that commit is a change.
git clone -q "$clean" "$work_dir/unpushed"; unpushed=$work_dir/unpushed
printf 'four\n' >> "$unpushed/orders.txt"; git_in "$unpushed" commit -qam fourth
# A repo that hides untracked files from status.
printf 'x\n' > "$hidden/notes.txt"; git -C "$hidden" config status.showUntrackedFiles no
serve $clean_port "$clean"; serve $committed_port "$committed"; serve $dirty_port "$dirty"
serve $untracked_port "$untracked"; serve $ignored_port "$ignored"; serve $plain_port "$plain"
serve $behind_port "$behind"; serve $missing_port "$clean/does-not-exist"; serve $subfolder_port "$clean/sub"
serve $unpushed_port "$unpushed"; serve $hidden_port "$hidden"
serve $outside_port "$clean"; printf 'python3 -m http.server %s --directory %s\n' $outside_port "$dirty" > "$work_dir/served/$outside_port.command"
serve $inside_port "$clean"; printf '/usr/bin/python3 -m http.server %s --directory=%s/sub\n' $inside_port "$clean" > "$work_dir/served/$inside_port.command"
serve $relative_port "$clean"; printf 'python3 -m http.server %s --directory ../dirty\n' $relative_port > "$work_dir/served/$relative_port.command"
serve $relative_option_port "$clean"; printf 'python3 -m http.server %s --directory=../dirty\n' $relative_option_port > "$work_dir/served/$relative_option_port.command"
serve $two_listeners_port "$clean"; serve $second_listener_pid "$dirty"
printf '%s\n%s\n' $two_listeners_port $second_listener_pid > "$work_dir/served/$two_listeners_port.pids"
serve $ignored_cwd_port "$ignored/node_modules"
serve $ignored_arg_port "$ignored"; printf 'python3 -m http.server %s --directory node_modules\n' $ignored_arg_port > "$work_dir/served/$ignored_arg_port.command"
expect "a server told to serve a folder outside by a relative path is refused" deny "$(run_guard $nav "$(url $relative_port)")"
expect "a server told --option=relative path outside is refused" deny "$(run_guard $nav "$(url $relative_option_port)")"
expect "a port with a clean and a changed listener is refused" deny "$(run_guard $nav "$(url $two_listeners_port)")"
expect "a server run from an ignored folder is refused" deny "$(run_guard $nav "$(url $ignored_cwd_port)")"
expect "a server told to serve an ignored folder is refused" deny "$(run_guard $nav "$(url $ignored_arg_port)")"
mkdir -p "$clean/node_modules/.bin"; printf 'x\n' > "$clean/node_modules/.bin/vite"
serve $dependency_script_port "$clean"; printf 'node %s/node_modules/.bin/vite --port %s\n' "$clean" $dependency_script_port > "$work_dir/served/$dependency_script_port.command"
expect "a server running a dependency's script from the ignored node_modules is allowed" allow "$(run_guard $nav "$(url $dependency_script_port)")"
serve $spaced_outside_port "$clean"; printf 'python3 -m http.server %s --directory %s/My Folder/dirty\n' $spaced_outside_port "$work_dir" > "$work_dir/served/$spaced_outside_port.command"
expect "an outside path with a space (an absolute word that names nothing) is refused" deny "$(run_guard $nav "$(url $spaced_outside_port)")"
serve $outside_file_port "$clean"; printf 'node %s/orders.txt\n' "$dirty" > "$work_dir/served/$outside_file_port.command"
expect "a server running a file outside its checkout is refused" deny "$(run_guard $nav "$(url $outside_file_port)")"
serve $two_clean_listeners_port "$clean"; serve $second_clean_listener_pid "$clean"
printf '%s\n%s\n' $two_clean_listeners_port $second_clean_listener_pid > "$work_dir/served/$two_clean_listeners_port.pids"
expect "a port with two clean listeners is allowed" allow "$(run_guard $nav "$(url $two_clean_listeners_port)")"
serve $subfolder_relative_port "$clean/sub"; printf 'python3 -m http.server %s --directory ../../dirty\n' $subfolder_relative_port > "$work_dir/served/$subfolder_relative_port.command"
expect "a relative path is resolved from the folder the server runs in" deny "$(run_guard $nav "$(url $subfolder_relative_port)")"
expect "a clean served checkout is allowed" allow "$(run_guard $nav "$(url $clean_port)")"
expect "a clean served checkout, from a *.localhost host, is allowed" allow "$(run_guard $nav "$(build_url_input "http://shop.localhost:$clean_port/")")"
expect "a folder inside a clean checkout is judged by the checkout" allow "$(run_guard $nav "$(url $subfolder_port)")"
expect "a checkout behind main with no change of its own is allowed" allow "$(run_guard $nav "$(url $behind_port)")"
expect "an ignored file does not count as a change" allow "$(run_guard $nav "$(url $ignored_port)")"
expect "a server told to serve a folder inside its checkout is allowed" allow "$(run_guard $nav "$(url $inside_port)")"
expect "a committed change since the merge base is refused" deny "$(run_guard $nav "$(url $committed_port)")"
expect "an uncommitted change is refused" deny "$(run_guard $nav "$(url $dirty_port)")"
expect "an untracked file is refused" deny "$(run_guard $nav "$(url $untracked_port)")"
expect "an untracked file is refused when the repo hides untracked files from status" deny "$(run_guard $nav "$(url $hidden_port)")"
expect "a local commit on main that origin lacks is refused" deny "$(run_guard $nav "$(url $unpushed_port)")"
expect "a server started in a clean folder that serves a changed folder is refused" deny "$(run_guard $nav "$(url $outside_port)")"
expect "127.0.0.1 is held like localhost: a changed served checkout is refused" deny "$(run_guard $nav "$(build_url_input "http://127.0.0.1:$dirty_port/")")"
expect "127.0.0.1 is held like localhost: a clean served checkout is allowed" allow "$(run_guard $nav "$(build_url_input "http://127.0.0.1:$clean_port/")")"
expect "[::1] is held like localhost: a changed served checkout is refused" deny "$(run_guard $nav "$(build_url_input "http://[::1]:$dirty_port/")")"
expect "[::1] is held like localhost: a clean served checkout is allowed" allow "$(run_guard $nav "$(build_url_input "http://[::1]:$clean_port/")")"
expect "[::1] with no port is refused" deny "$(run_guard $nav "$(build_url_input "http://[::1]/")")"
expect "a port nobody listens on is refused" deny "$(run_guard $nav "$(url $idle_port)")"
expect "a served folder that is not a git checkout is refused" deny "$(run_guard $nav "$(url $plain_port)")"
expect "a served folder that does not exist is refused" deny "$(run_guard $nav "$(url $missing_port)")"
expect "a URL with no port is refused" deny "$(run_guard $nav "$(build_url_input http://localhost/orders)")"
expect "a listed staging host with a port is refused even when the port is clean" deny "$(run_guard $nav "$(build_url_input "https://staging.example.test:$clean_port/")")"
expect "a call with a clean and a changed port is refused" deny "$(run_guard $nav "$(jq -cn --arg a "http://localhost:$clean_port" --arg b "http://localhost:$dirty_port" '{urls: [$a, $b]}')")"
expect "the denial says reproducing on an unchanged checkout is not held" yes "$(grep -qF "reproducing a problem on a checkout with no changes is not held" "$work_dir/last-output" && echo yes || echo no)"
run_guard $nav "$(url $clean_port)" repro-ok > /dev/null
expect "a click after an allowed navigation is allowed" allow "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' repro-ok)"
serve $clean_port "$committed"
expect "a click is judged by the folder serving the remembered port now" deny "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' repro-ok)"
serve $clean_port "$clean"
run_guard $nav "$(url $dirty_port)" repro-no > /dev/null
expect "a click after a refused navigation is refused" deny "$(run_guard mcp__Claude_Browser__click '{"selector":"#buy"}' repro-no)"
session_folder=$clean
expect "a clean session folder does not open a changed app on another port" deny "$(run_guard $nav "$(url $dirty_port)")"
session_folder=$dirty
expect "a changed session folder may open a clean app" allow "$(run_guard $nav "$(url $clean_port)")"
unset session_folder

# --- the real lsof and ps: a server started from a clean checkout is allowed, from a changed one refused -------------
if command -v python3 > /dev/null && PATH=$real_path command -v lsof > /dev/null; then
  (cd "$clean" && exec python3 -u -m http.server 0 --bind 127.0.0.1 > "$work_dir/server.log" 2>&1) &
  server_pids=$!; disown
  for _ in $(seq 50); do grep -q 'port [0-9]' "$work_dir/server.log" 2> /dev/null && break; sleep 0.1; done
  real_port=$(grep -oE 'port [0-9]+' "$work_dir/server.log" | head -n 1 | grep -oE '[0-9]+' || true)
  if [ -n "$real_port" ]; then
    expect "real lsof: a server started in a clean checkout is allowed" allow "$(PATH=$real_path run_guard $nav "$(url "$real_port")")"
  else
    fail "real lsof: the test server did not start"
  fi
else
  echo "skip the real lsof case: python3 or lsof is missing"
fi

# --- reads nothing it cannot ----------------------------------------------------------------------------------
expect "a Stop payload prints nothing" "" "$(jq -n '{hook_event_name: "Stop"}' | bash "$guard")"
rm -f "$KC_QA_HOSTS_FILE"
expect "no hosts file: localhost is still held" deny "$(run_guard $nav "$(build_url_input http://localhost:3000)")"
expect "no hosts file: another host passes" allow "$(run_guard $nav "$(build_url_input https://staging.example.test)")"

# --- says so when it cannot remember the host ---------------------------------------------------------------
printf 'staging.example.test\n' > "$KC_QA_HOSTS_FILE"
blocked_state=$KC_QA_HOSTS_FILE/state # a file is in the way, so the folder cannot be made
warning=$(jq -n --arg url "http://localhost:3000" --arg cwd "$repo" \
  '{hook_event_name: "PreToolUse", tool_name: "mcp__Claude_Browser__navigate", session_id: "s9", cwd: $cwd, tool_input: {url: $url}}' \
  | KC_QA_STATE_DIR=$blocked_state bash "$guard" 2>&1 > /dev/null || true)
if grep -q 'could not remember the authority' <<< "$warning"; then ok "an unwritable state folder is reported on stderr"; else fail "an unwritable state folder is reported on stderr (got: $warning)"; fi

echo "$failures failed"
[ "$failures" -eq 0 ]

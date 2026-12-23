#!/usr/bin/env bash
# Tests hooks/load-rules.sh and the scripts/pages-for.sh it asks: which rules pages a file gets, that each is given once per session and agent and
# again after a compaction, and that the text stays small enough for Claude Code to pass on whole.
set -euo pipefail

plugin_dir=$(cd "$(dirname "$0")/.." && pwd)
hook=$plugin_dir/hooks/load-rules.sh
work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT
export KC_DEV_STATE_DIR=$work_dir/state
# Every session that opens code pays for this page: about 1,000 tokens at most.
readonly MAX_CODE_PAGE_BYTES=4096
readonly MAX_HOOK_CHARS=10000
failures=0
expect() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (expected '$2', got '$3')"; failures=$((failures + 1)); fi
}

# add_file <path> [<text>]: writes a file in the test repo and prints its path.
add_file() {
  mkdir -p "$(dirname "$work_dir/repo/$1")"
  printf '%s\n' "${2:-x}" > "$work_dir/repo/$1"
  printf '%s' "$work_dir/repo/$1"
}
# run_hook <session> <file> [<tool>] [<agent>]: prints the text the hook adds.
run_hook() {
  jq -n --arg session "$1" --arg file "$2" --arg tool "${3:-Read}" --arg agent "${4:-}" \
    '{hook_event_name: "PostToolUse", session_id: $session, tool_name: $tool, tool_input: {file_path: $file}}
     + (if $agent == "" then {} else {agent_id: $agent} end)' |
    bash "$hook" | jq -r '.hookSpecificOutput.additionalContext // empty'
}
# The titles of the pages in a hook's text, joined by commas.
list_titles() { sed -n 's/^# //p' | paste -sd, -; }
# titles_for <path> [<text>]: the pages a file gets in a session of its own.
titles_for() {
  run_hook "$(basename "$(mktemp -u fresh-XXXXXXXX)")" "$(add_file "$@")" | list_titles
}

git init -q "$work_dir/repo"

# --- which pages a file gets ------------------------------------------------------------------
expect "a script gets the code page" "Any code" "$(titles_for tools/sync.py)"
expect "a document gets nothing" "" "$(titles_for README.md)"
expect "a TypeScript file adds typed code" "Any code,Typed code" "$(titles_for src/total.ts 'export const total = 1')"
expect "a React file adds React" "Any code,React,Typed code" "$(titles_for src/Cart.tsx 'export const Cart = () => null')"
expect "a React test adds tests" "Any code,React,Tests,Typed code" "$(titles_for src/Cart.test.tsx 'it.todo("sums")')"
expect "a Rails model gets Rails" "Any code,Rails" "$(titles_for app/models/order.rb 'class Order; end')"
expect "a Rails spec gets tests" "Any code,Rails,Tests" "$(titles_for spec/models/order_spec.rb 'describe Order')"
expect "a controller gets security" "Any code,Rails,Code that handles requests" "$(titles_for app/controllers/orders_controller.rb 'class OrdersController; end')"
expect "code with dates gets dates" "Any code,Dates and times" "$(titles_for lib/due.py 'due = datetime.now()')"
expect "code with a query gets data" "Any code,Code that reads data,Rails" "$(titles_for app/queries/late.rb 'Order.where(late: true)')"
expect "code with a translation gets text rules" "Any code,Translated text,Typed code" "$(titles_for src/label.ts 'const t = useTranslations("cart")')"
expect "a language file gets text rules" "Translated text" "$(titles_for locales/en.json '{"cart": "Cart"}')"
expect "a YAML language file gets text rules" "Translated text" "$(titles_for config/locales/en.yml 'en:')"
expect "a component without translations gets none" "Any code,React,Typed code" "$(titles_for src/List.tsx '  {names.map((name) => <li key={name}>{name}</li>)}')"
expect "a function ending in t is no translation" "Any code,Typed code" "$(titles_for src/parts.ts "const parts = format('a')")"
expect "a manifest gets dependencies" "Dependencies" "$(titles_for package.json '{}')"
expect "a nested manifest gets dependencies" "Dependencies" "$(titles_for apps/shop/package.json '{}')"
expect "a document beside routes gets nothing" "" "$(titles_for api/README.md)"
expect "a deep route gets security" "Any code,Code that handles requests,Typed code" "$(titles_for src/api/orders/list.ts 'export const list = 1')"
expect "a route file gets security" "Any code,Code that handles requests,Typed code" "$(titles_for src/orders/route.ts 'export const GET = 1')"
for skipped in node_modules/lib/index.js vendor/lib/index.js services/shop/vendor/lib/a.go web/dist/index.js src/cart.min.js .git/hooks/z.sh; do
  expect "$skipped gets nothing" "" "$(titles_for "$skipped")"
done
expect "a request file in CommonJS gets security" "Any code,Code that handles requests" "$(titles_for src/routes/cart.cjs)"
expect "a vendor folder of the app's own is code" "Any code,Rails,Code that handles requests" "$(titles_for app/controllers/vendor/orders_controller.rb 'class OrdersController; end')"
while IFS='|' read -r date_file date_call; do
  expect "$date_call in $date_file gets dates" yes "$([[ "$(titles_for "$date_file" "$date_call")" == *"Dates and times"* ]] && echo yes || echo no)"
done <<'DATES'
a.go|now := time.Now()
a.cs|var now = DateTime.Now;
a.php|$year = date("Y");
a.rs|let now = Utc::now();
a.swift|let now = Date()
a.kt|val now = Instant.now()
a.sh|now=$(date +%s)
a.py|today = date.today()
DATES
expect "an update call is no date" "Any code" "$(titles_for b.php "cart.update(x);")"
expect "a Rails view's translation gets text rules" "Translated text" "$(titles_for app/views/a.html.erb "<%= t '.title' %>")"
expect "a translation that starts the line counts" "Any code,Rails,Translated text" "$(titles_for app/a.rb "t('.a')")"
expect "lowercase SQL gets data" "Any code,Code that reads data" "$(titles_for c.py 'cur.execute("select a from b")')"
expect "SQL over several lines gets data" "Any code,Code that reads data" "$(titles_for d.py $'SELECT a\nFROM b')"
expect "lowercase SQL over several lines gets data" "Any code,Code that reads data" "$(titles_for e.py $'  select a\n  from b')"
expect "SQL with SELECT on its own line gets data" "Any code,Code that reads data" "$(titles_for f.py $'SELECT\n  a\nFROM b')"
expect "the pages for all code name the same files" 1 "$(sed -n 3p "$plugin_dir"/rules/{code,datetime,performance}.md | sort -u | grep -c '')"
expect "a missing file gets nothing" "" "$(run_hook missing "$work_dir/repo/none.ts" | list_titles)"

# A folder above the repo picks no page.
mkdir -p "$work_dir/api/shop/src"
git init -q "$work_dir/api/shop"
echo 'export const total = 1' > "$work_dir/api/shop/src/total.ts"
expect "a folder above the repo picks nothing" "Any code,Typed code" "$(run_hook above "$work_dir/api/shop/src/total.ts" | list_titles)"
mkdir -p "$work_dir/vendor"
cp -R "$work_dir/api/shop" "$work_dir/vendor/shop"
expect "a folder above the repo skips nothing" "Any code,Typed code" "$(run_hook vendored "$work_dir/vendor/shop/src/total.ts" | list_titles)"

# Installed code stays skipped as a submodule and outside any repo.
git init -q "$work_dir/lib"
git -C "$work_dir/lib" -c user.name=t -c user.email=t@example.test commit -q --allow-empty -m lib
git -C "$work_dir/repo" -c protocol.file.allow=always submodule --quiet add "$work_dir/lib" vendor/lib2
mkdir -p "$work_dir/loose/vendor/lib"
echo 'x' | tee "$work_dir/repo/vendor/lib2/a.go" > "$work_dir/loose/vendor/lib/a.go"
expect "a submodule in vendor gets nothing" "" "$(run_hook submodule "$(cd "$work_dir/repo" && pwd -P)/vendor/lib2/a.go")"
expect "a vendor folder outside a repo gets nothing" "" "$(run_hook loose "$work_dir/loose/vendor/lib/a.go")"

# --- once per session and agent ---------------------------------------------------------------
total_file=$(add_file src/total.ts 'export const total = 1')
cart_file=$(add_file src/Cart.tsx 'export const Cart = () => null')
expect "the first open gives the pages" "Any code,Typed code" "$(run_hook same "$total_file" | list_titles)"
expect "the second open gives nothing" "" "$(run_hook same "$total_file" Edit)"
expect "another file gives only what is new" "React" "$(run_hook same "$cart_file" Write | list_titles)"
expect "a subagent gets its own" "Any code,Typed code" "$(run_hook same "$total_file" Read agent-1 | list_titles)"
jq -n '{hook_event_name: "SessionStart", session_id: "same", source: "compact"}' | bash "$hook"
expect "a compaction gives them again" "Any code,Typed code" "$(run_hook same "$total_file" | list_titles)"
expect "the subagent's are left alone" "" "$(run_hook same "$total_file" Read agent-1 | list_titles)"

for _ in 1 2 3 4 5 6; do run_hook race "$total_file" & done > "$work_dir/race"
wait
expect "files opened at once give each page once" 2 "$(grep -c '^# ' "$work_dir/race")"

# --- bad input never stops the work -----------------------------------------------------------
status=0; printf 'not json' | bash "$hook" > "$work_dir/out" || status=$?
expect "unreadable input is silent" "0 0" "$status $(wc -c < "$work_dir/out" | tr -d ' ')"
expect "a session id with a path in it is refused" "" "$(run_hook ../up "$total_file")"

# --- size -------------------------------------------------------------------------------------
every_page_file=$(add_file api/orders/route.test.tsx 'new Date(); useTranslations("a"); db.query("SELECT a FROM b")')
first_text=$(run_hook big "$every_page_file")
expect "the largest text is passed on whole" yes "$([ ${#first_text} -lt $MAX_HOOK_CHARS ] && echo yes || echo "${#first_text} chars")"
code_page_bytes=$(wc -c < "$plugin_dir/rules/code.md" | tr -d ' ')
expect "the page every code file gets stays small" yes "$([ "$code_page_bytes" -le $MAX_CODE_PAGE_BYTES ] && echo yes || echo "$code_page_bytes bytes")"

# A page too big for one text waits for the next file instead of being lost.
cp -R "$plugin_dir" "$work_dir/plugin"
for page in code types; do
  { printf -- '---\npaths:\n  - "**/*.ts"\n---\n# %s\n' "$page"; printf 'word %.0s' $(seq 1 1200); echo; } > "$work_dir/plugin/rules/$page.md"
done
hook=$work_dir/plugin/hooks/load-rules.sh
expect "a page that does not fit is held back" "code" "$(run_hook split "$total_file" | list_titles)"
expect "and given on the next file" "types" "$(run_hook split "$total_file" | list_titles)"

[ "$failures" -eq 0 ] || { echo "$failures failed"; exit 1; }
echo "all passed"

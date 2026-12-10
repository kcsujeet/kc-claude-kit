#!/usr/bin/env bash
# Tests scripts/select-topics.sh against small diffs written in a scratch repo.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
select_topics="$(dirname "$tests_dir")/scripts/select-topics.sh"

# Writes a diff adding <line> to each of the given paths, and their file list,
# into <case-dir>; the files themselves hold <line> under <case-dir>/repo.
make_case() {
  local case_dir=$1 added_line=$2 changed_path
  shift 2
  mkdir -p "$case_dir/repo"
  : > "$case_dir/review.diff"
  : > "$case_dir/changed-files.txt"
  for changed_path in "$@"; do
    mkdir -p "$(dirname "$case_dir/repo/$changed_path")"
    printf '%s\n' "$added_line" > "$case_dir/repo/$changed_path"
    printf '%s\n' "$changed_path" >> "$case_dir/changed-files.txt"
    printf -- '--- a/%s\n+++ b/%s\n@@ -0,0 +1 @@\n+%s\n' "$changed_path" "$changed_path" "$added_line" >> "$case_dir/review.diff"
  done
}

select_topics_output() {
  bash "$select_topics" "$1/review.diff" "$1/changed-files.txt" "$1/repo"
}

topics_for() {
  select_topics_output "$1" | sed -n 1p
}

# --- a Ruby-only change ------------------------------------------------------
make_case "$work_dir/ruby" '  def total = items.sum(&:price)' app/models/order.rb
ruby_output=$(select_topics_output "$work_dir/ruby")
expect_eq "ruby: rails runs, react, datetime and i18n don't" \
  "TOPICS=naming,clarity,structure,simplicity,rails,testing,correctness,security,performance" "$(printf '%s\n' "$ruby_output" | sed -n 1p)"
expect_contains "ruby: react's N/A reason is printed" \
  "react: N/A (no .jsx or .tsx file, and no changed JS or TS file imports React or a React library or defines a hook)" "$ruby_output"
expect_contains "ruby: rails names the file that triggered it" "rails: run (app/models/order.rb)" "$ruby_output"

# --- a React change ----------------------------------------------------------
make_case "$work_dir/tsx" '  return <OrderList orders={orders} />' src/orders/OrderList.tsx
expect_eq "tsx: react runs, rails doesn't" \
  "TOPICS=naming,clarity,structure,simplicity,react,testing,correctness,security,performance" "$(topics_for "$work_dir/tsx")"

# A hook in a .ts file is React code too.
make_case "$work_dir/hook" "import { useState } from 'react'" src/orders/useOrders.ts
expect_eq "ts hook importing react: react runs" \
  "TOPICS=naming,clarity,structure,simplicity,react,testing,correctness,security,performance" "$(topics_for "$work_dir/hook")"

# A plain .ts module is not.
make_case "$work_dir/plain-ts" 'export const sum = (a: number, b: number) => a + b' src/math.ts
expect_eq "plain ts: react doesn't run" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness,security,performance" "$(topics_for "$work_dir/plain-ts")"

# A read hook built on a React data library imports nothing from 'react' itself.
make_case "$work_dir/query-hook" "import { useQuery } from '@tanstack/react-query'" src/orders/useOrders.ts
expect_eq "hook on @tanstack/react-query: react runs" \
  "TOPICS=naming,clarity,structure,simplicity,react,testing,correctness,security,performance" "$(topics_for "$work_dir/query-hook")"

# A hook that only calls other hooks imports no React library at all; in a React repo it is
# still React code.
make_case "$work_dir/composed-hook" 'export function useOrderCount() { return useOrders().data?.length ?? 0 }' src/orders/useOrderCount.ts
printf '{ "dependencies": { "react": "^19.1.0" } }\n' > "$work_dir/composed-hook/repo/package.json"
expect_eq "hook composing other hooks in a React repo: react runs" \
  "TOPICS=naming,clarity,structure,simplicity,react,testing,correctness,security,performance" "$(topics_for "$work_dir/composed-hook")"

# The same shape in a Vue repo is a composable, not React.
make_case "$work_dir/vue-composable" 'export function useOrderCount() { return computed(() => orders.value.length) }' src/composables/useOrderCount.ts
printf '{ "dependencies": { "vue": "^3.5.0" } }\n' > "$work_dir/vue-composable/repo/package.json"
expect_eq "use… function in a Vue repo: react doesn't run" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness,security,performance" "$(topics_for "$work_dir/vue-composable")"

# --- dates, translations, locale files, the repo's own conventions -----------
make_case "$work_dir/dates" '  expires_at = 30.days.from_now' lib/orders/expiry.py
expect_contains "dates: an added duration runs datetime" \
  "TOPICS=naming,clarity,structure,simplicity,datetime," "$(topics_for "$work_dir/dates")"

make_case "$work_dir/call" "  const title = t('orders.title')" src/orders/title.js
expect_contains "a translation call runs i18n without a locale file" ",i18n," "$(topics_for "$work_dir/call")"

make_case "$work_dir/locale" '  "ordersTitle": "Orders"' public/locales/en/orders.json
expect_contains "a locale file runs i18n" ",i18n," "$(topics_for "$work_dir/locale")"

make_case "$work_dir/conventions" '  def total = 0' app/models/order.rb
mkdir -p "$work_dir/conventions/repo/.claude"
printf '# Conventions\n' > "$work_dir/conventions/repo/.claude/review-conventions.md"
expect_contains "review-conventions.md runs project-conventions" \
  "performance,project-conventions" "$(topics_for "$work_dir/conventions")"

make_case "$work_dir/review-guide" '  def total = 0' app/models/order.rb
printf '# Review\n' > "$work_dir/review-guide/repo/app/REVIEW.md"
expect_contains "a REVIEW.md over a changed file runs project-conventions" \
  "performance,project-conventions" "$(topics_for "$work_dir/review-guide")"
make_case "$work_dir/review-guide-elsewhere" '  def total = 0' app/models/order.rb
mkdir -p "$work_dir/review-guide-elsewhere/repo/docs"
printf '# Review\n' > "$work_dir/review-guide-elsewhere/repo/docs/review-api.md"
expect_contains "a review guide in an untouched folder does not" \
  "project-conventions: N/A" "$(select_topics_output "$work_dir/review-guide-elsewhere")"

# --- security: request handling runs it, and nothing else does -----------------
# (lib/risk-paths.sh is sourced here and by pass-size.sh, so both tests run its code.)
make_case "$work_dir/controller" '  def show; end' app/controllers/orders_controller.rb
expect_contains "a controller file runs security, after correctness" "correctness,security" "$(topics_for "$work_dir/controller")"
expect_contains "security names the file that triggered it" "security: run (app/controllers/orders_controller.rb)" \
  "$(select_topics_output "$work_dir/controller")"

make_case "$work_dir/route-handler" '  return Response.json({})' src/app/api/orders/route.ts
expect_contains "an API route handler runs security" ",security" "$(topics_for "$work_dir/route-handler")"

make_case "$work_dir/auth-file" '  const ok = true' src/lib/session-store.ts
expect_contains "an auth or session file runs security" ",security" "$(topics_for "$work_dir/auth-file")"

make_case "$work_dir/reads-params" '  total = params[:total]' lib/orders/total.rb
reads_params=$(select_topics_output "$work_dir/reads-params")
expect_contains "an added line reading request input runs security, outside any handler path" ",security" "$(printf '%s\n' "$reads_params" | sed -n 1p)"
expect_contains "security names the line that triggered it" "security: run (an added line reads request input or declares a handler: total = params[:total])" "$reads_params"

make_case "$work_dir/express" '  app.get("/orders/:id", show)' src/server.js
expect_contains "an express route added to a plain file runs security" ",security" "$(topics_for "$work_dir/express")"

make_case "$work_dir/model-only" '  def total = items.sum(&:price)' app/models/order.rb
model_only=$(select_topics_output "$work_dir/model-only")
expect_contains "AI: a model with no request input still runs security, naming the file (fails safe)" \
  "security: run (app/models/order.rb adds code (any input it handles may be untrusted))" "$model_only"

make_case "$work_dir/controller-spec" '  get "/orders", params: { id: 1 }' spec/controllers/orders_controller_spec.rb
expect_eq "a controller spec alone does not run security" \
  "TOPICS=naming,clarity,structure,simplicity,rails,testing,correctness" "$(topics_for "$work_dir/controller-spec")"

make_case "$work_dir/prose" 'Read the id with params[:id].' docs/routing.md
expect_eq "prose that mentions params does not run security" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness" "$(topics_for "$work_dir/prose")"

make_case "$work_dir/security-and-conventions" '  def show; end' app/controllers/orders_controller.rb
mkdir -p "$work_dir/security-and-conventions/repo/.claude"
printf '# Conventions\n' > "$work_dir/security-and-conventions/repo/.claude/review-conventions.md"
expect_contains "security sits between correctness and project-conventions" "correctness,security,performance,project-conventions" \
  "$(topics_for "$work_dir/security-and-conventions")"

# In the plugin cache layout (cache/<marketplace>/<plugin>/<version>) kc-handbook is not a
# sibling folder but the highest version under its own name.
cache_dir="$work_dir/cache/shop-kit"
mkdir -p "$cache_dir/kc-reviewer" "$cache_dir/kc-handbook/2.6.0/scripts/lib" "$cache_dir/kc-handbook/2.6.1/scripts/lib"
cp -R "$(dirname "$tests_dir")" "$cache_dir/kc-reviewer/3.0.0"
printf "request_surface_pattern='CACHED_OLD'\n" > "$cache_dir/kc-handbook/2.6.0/scripts/lib/request-surface-pattern.sh"
printf "request_surface_pattern='cached_newest'\n" > "$cache_dir/kc-handbook/2.6.1/scripts/lib/request-surface-pattern.sh"
make_case "$work_dir/cached" '  cached_newest = 1' lib/orders/total.rb
cached_output=$(bash "$cache_dir/kc-reviewer/3.0.0/scripts/select-topics.sh" "$work_dir/cached/review.diff" "$work_dir/cached/changed-files.txt" "$work_dir/cached/repo")
expect_contains "cache layout: the highest kc-handbook version's request_surface_pattern runs security" \
  "security: run (an added line reads request input or declares a handler: cached_newest = 1)" "$cached_output"
rm -rf "$cache_dir/kc-handbook"
expect_contains "cache layout: no kc-handbook is a usage error naming it" "kc-handbook" \
  "$(bash "$cache_dir/kc-reviewer/3.0.0/scripts/select-topics.sh" "$work_dir/cached/review.diff" "$work_dir/cached/changed-files.txt" "$work_dir/cached/repo" 2>&1 || true)"

# --- WALK: every changed non-test source file is walked; a public path is the stronger form ---
walk_line_for() { select_topics_output "$1" | grep '^WALK='; }
make_case "$work_dir/walk-route" 'x = 1' src/app/public/orders/page.tsx
expect_eq "a page under a public route: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-route")"
expect_contains "WALK=required carries its reason" "walk: public or guest path, walk it as every audience that can reach it, signed out included (src/app/public/orders/page.tsx)" \
  "$(select_topics_output "$work_dir/walk-route")"

# Only the path decides: no text on a changed line does.
make_case "$work_dir/walk-skip" '  skip_before_action :authenticate_user!' app/controllers/pay_controller.rb
expect_eq "an added skip of the authenticate filter in an ordinary controller: WALK=required, without the signed-out reason" "WALK=required" "$(walk_line_for "$work_dir/walk-skip")"

make_case "$work_dir/walk-flag" '  const canEdit = !isPublic && !locked' src/orders/edit.ts
expect_eq "an added public flag in an ordinary source file: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-flag")"

expect_eq "a model change: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/model-only")"
expect_eq "a controller with no public path: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/controller")"

make_case "$work_dir/walk-spec" 'x = 1' src/app/public/orders/page.test.tsx
expect_eq "a test under a public route: WALK=not-required" "WALK=not-required" "$(walk_line_for "$work_dir/walk-spec")"

make_case "$work_dir/walk-asset" 'x' public/images/logo.svg
expect_eq "a static asset under public/: WALK=not-required" "WALK=not-required" "$(walk_line_for "$work_dir/walk-asset")"

make_case "$work_dir/walk-docs" 'An anonymous visitor hits skip_before_action :authenticate and sees isPublic pages.' docs/auth.md
expect_eq "a markdown file naming public flags: WALK=not-required" "WALK=not-required" "$(walk_line_for "$work_dir/walk-docs")"

make_case "$work_dir/walk-script" '# anonymous: skip_before_action :authenticate, isPublic, guest_token' scripts/check-flags.sh
expect_eq "a shell script is source: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-script")"

make_case "$work_dir/walk-controller" '  def show; end' app/controllers/public/orders_controller.rb
expect_eq "a controller under public/: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-controller")"
make_case "$work_dir/walk-routes" 'get "/orders"' config/routes.rb
expect_eq "a route file: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-routes")"

make_case "$work_dir/walk-vue" '  const isPublic = route.meta.open' src/pages/OrderPage.vue
expect_eq "a .vue page with a public flag but no public path: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-vue")"

for visitor_path in src/anonymous/view.ts src/portal/home.tsx src/orders.routes.ts src/routes/orders.ts src/guest/index.vue; do
  walk_branch_case="$work_dir/walk-branch-$(printf '%s' "$visitor_path" | tr '/.' '--')"
  make_case "$walk_branch_case" 'x = 1' "$visitor_path"
  expect_eq "$visitor_path: WALK=required" "WALK=required" "$(walk_line_for "$walk_branch_case")"
done

make_case "$work_dir/walk-declared" 'x = 1' src/share/view.ts
expect_eq "a path no list names is still source: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-declared")"
expect_contains "a path no list names has no signed-out reason" "walk: the diff changes source behaviour" "$(select_topics_output "$work_dir/walk-declared")"
expect_eq "a path no list names has no signed-out line" "0" "$(select_topics_output "$work_dir/walk-declared" | grep -c 'signed out included' || true)"
mkdir -p "$work_dir/walk-declared/repo/.claude"
printf '# shared links are open\n\n(^|/)other/\n(^|/)share/' > "$work_dir/walk-declared/repo/.claude/public-paths.txt"
expect_eq "a path in .claude/public-paths.txt, after a comment and a blank line, on a last line with no newline: WALK=required" "WALK=required" "$(walk_line_for "$work_dir/walk-declared")"

# A changed class that a class on a public path inherits from reaches signed-out visitors too.
make_case "$work_dir/walk-inherited" 'class Api::V2::OrderSerializer < BaseSerializer' app/serializers/api/v2/order_serializer.rb
mkdir -p "$work_dir/walk-inherited/repo/app/serializers/api/v2/public"
printf 'class Api::V2::Public::OrderSerializer < Api::V2::OrderSerializer\nend\n' > "$work_dir/walk-inherited/repo/app/serializers/api/v2/public/order_serializer.rb"
expect_contains "a class a public class inherits from: the signed-out reason, naming the inheritor" "signed out included (app/serializers/api/v2/order_serializer.rb is inherited by app/serializers/api/v2/public/order_serializer.rb)" "$(select_topics_output "$work_dir/walk-inherited")"
# shellcheck source=../../kc-handbook/tests/lib/denied-system-temp.sh
. "$tests_dir/../../kc-handbook/tests/lib/denied-system-temp.sh"
denied_temp_bin=$(kc_make_denied_temp_bin "$work_dir")
expect_contains "the system temp folder denied: the inheritor is still found" "is inherited by app/serializers/api/v2/public/order_serializer.rb" "$(PATH="$denied_temp_bin:$PATH" select_topics_output "$work_dir/walk-inherited")"

make_case "$work_dir/walk-inherited-private" 'export class OrderCard extends Card {}' src/orders/OrderCard.ts
printf 'export class AdminOrderCard extends OrderCard {}\n' > "$work_dir/walk-inherited-private/repo/src/orders/AdminOrderCard.ts"
expect_eq "a class only a private class inherits from: no signed-out line" "0" "$(select_topics_output "$work_dir/walk-inherited-private" | grep -c 'signed out included' || true)"

make_case "$work_dir/walk-inherited-prefix" 'class OrderSerializer < BaseSerializer' app/serializers/order_serializer.rb
mkdir -p "$work_dir/walk-inherited-prefix/repo/app/public"
printf 'class Public::OrderSerializerV2 < OrderSerializerV2\nend\n' > "$work_dir/walk-inherited-prefix/repo/app/public/order_serializer_v2.rb"
expect_eq "a public class inheriting a longer name with the same start: no signed-out line" "0" "$(select_topics_output "$work_dir/walk-inherited-prefix" | grep -c 'signed out included' || true)"
expect_contains "the declared path is the reason" "(src/share/view.ts)" "$(select_topics_output "$work_dir/walk-declared")"

# Private source change: required, one walk-item per changed non-test source file.
make_case "$work_dir/walk-private" '  def total = 0' app/models/order.rb app/services/pricing.rb spec/models/order_spec.rb
walk_private=$(select_topics_output "$work_dir/walk-private")
expect_eq "a private source change: WALK=required" "WALK=required" "$(printf '%s\n' "$walk_private" | grep '^WALK=')"
expect_eq "a private source change: one walk-item per non-test source file, none for the spec" \
  "walk-item: app/models/order.rb surface: unit
walk-item: app/services/pricing.rb surface: unit" "$(printf '%s\n' "$walk_private" | grep '^walk-item:')"
expect_eq "a private source change does not claim a signed-out audience" "0" "$(printf '%s\n' "$walk_private" | grep -c 'signed out' || true)"

# QA surface per walk-item (kc_get_qa_surface in lib/qa-surface.sh): browser, api, terminal, unit; a repo overrides it in .claude/qa-surfaces.txt.
make_case "$work_dir/walk-surface" 'x = 1' src/ui/Cart.tsx app/views/orders/show.html.erb app/controllers/orders_controller.rb src/api/orders.ts app/public/orders/page.tsx app/public/orders_controller.rb scripts/sync.sh jobs/cleanup.rb lib/pricing.rb lib/cli/run.rb src/share/view.ts pages/api/orders.ts app/api/orders/route.ts app/controllers/pages/x_controller.rb src/pages/Cart.ts src/public/summary.rb
mkdir -p "$work_dir/walk-surface/repo/.claude"
printf '# surfaces\nlib/cli/* terminal\nsrc/ui/Cart.tsx unit\nlib/pricing.rb nonsense\n' > "$work_dir/walk-surface/repo/.claude/qa-surfaces.txt"
printf '^src/share/\n' > "$work_dir/walk-surface/repo/.claude/public-paths.txt"
surface_lines=$(select_topics_output "$work_dir/walk-surface" | grep '^walk-item:')
expect_contains "surface: a view template is browser" "walk-item: app/views/orders/show.html.erb surface: browser" "$surface_lines"
expect_contains "surface: a controller is api" "walk-item: app/controllers/orders_controller.rb surface: api" "$surface_lines"
expect_contains "surface: an api folder file is api" "walk-item: src/api/orders.ts surface: api" "$surface_lines"
expect_contains "surface: a page under a public folder is browser (browser matches first)" "walk-item: app/public/orders/page.tsx surface: browser" "$surface_lines"
expect_contains "surface: a public controller is api" "walk-item: app/public/orders_controller.rb surface: api" "$surface_lines"
expect_contains "surface: a shell script is terminal" "walk-item: scripts/sync.sh surface: terminal" "$surface_lines"
expect_contains "surface: a job file is terminal" "walk-item: jobs/cleanup.rb surface: terminal" "$surface_lines"
expect_contains "surface: any other source is unit (an override naming no surface is skipped)" "walk-item: lib/pricing.rb surface: unit" "$surface_lines"
expect_contains "surface: the override file wins over the built-in patterns" "walk-item: src/ui/Cart.tsx surface: unit" "$surface_lines"
expect_contains "surface: an override glob can make a library file terminal" "walk-item: lib/cli/run.rb surface: terminal" "$surface_lines"
expect_contains "surface: a pages/api file is api, not browser" "walk-item: pages/api/orders.ts surface: api" "$surface_lines"
expect_contains "surface: a route handler under app/api is api" "walk-item: app/api/orders/route.ts surface: api" "$surface_lines"
expect_contains "surface: a controller under a pages folder is api" "walk-item: app/controllers/pages/x_controller.rb surface: api" "$surface_lines"
expect_contains "surface: a non-UI file under a pages folder is browser" "walk-item: src/pages/Cart.ts surface: browser" "$surface_lines"
expect_contains "surface: a file only the built-in public list matches is api" "walk-item: src/public/summary.rb surface: api" "$surface_lines"
expect_contains "surface: a path in the repo's public-paths.txt is api" "walk-item: src/share/view.ts surface: api" "$surface_lines"
make_case "$work_dir/walk-surface-default" 'x = 1' src/ui/Cart.tsx
expect_contains "surface: with no override file the built-in patterns apply" "walk-item: src/ui/Cart.tsx surface: browser" "$(select_topics_output "$work_dir/walk-surface-default")"

# Public case keeps its stronger reason and lists its walk-item too.
expect_contains "a public source change lists its walk-item" "walk-item: src/app/public/orders/page.tsx" "$(select_topics_output "$work_dir/walk-route")"

# Docs-only, lockfile-only, config-only and test-only diffs have nothing to walk.
make_case "$work_dir/walk-lock" 'x' package-lock.json
expect_eq "a lockfile-only diff: WALK=not-required" "WALK=not-required" "$(walk_line_for "$work_dir/walk-lock")"
make_case "$work_dir/walk-config" 'x: 1' config/settings.yml
expect_eq "a config-only diff: WALK=not-required" "WALK=not-required" "$(walk_line_for "$work_dir/walk-config")"
expect_eq "a docs-only diff: no walk-item lines" "0" "$(select_topics_output "$work_dir/walk-docs" | grep -c '^walk-item:' || true)"
expect_eq "a test-only diff: no walk-item lines" "0" "$(select_topics_output "$work_dir/walk-spec" | grep -c '^walk-item:' || true)"

# Dimensions a walk must cover: each one the added lines of a UI file vary along is a walk-dimension line.
get_walk_dimensions() { select_topics_output "$1" | sed -n 's/^walk-dimension: [^:]*: //p' | paste -sd, -; }
make_case "$work_dir/walk-dim-sx" "<Box sx={{ containerType: 'size', pt: '20cqw' }} />" src/cart/Total.tsx
expect_eq "dimension: a style-object key is viewport" "viewport" "$(get_walk_dimensions "$work_dir/walk-dim-sx")"
make_case "$work_dir/walk-dim-class" '<div className="absolute w-1/2 p-4" />' src/cart/Total.tsx
expect_eq "dimension: utility classes are viewport" "viewport" "$(get_walk_dimensions "$work_dir/walk-dim-class")"
make_case "$work_dir/walk-dim-locale" 'const label = t("cart.total")' src/cart/Total.tsx
expect_eq "dimension: a translation call is locale" "locale" "$(get_walk_dimensions "$work_dir/walk-dim-locale")"
make_case "$work_dir/walk-dim-print" 'const onClick = () => window.print()' src/cart/Total.tsx
walk_dim_print=$(get_walk_dimensions "$work_dir/walk-dim-print")
expect_contains "dimension: a print stylesheet is print" "print" "$walk_dim_print"
make_case "$work_dir/walk-dim-dialog" 'const onSubmit = methods.handleSubmit(saveAddress)' src/cart/AddressForm.tsx
expect_eq "dimension: a form submit is exits" "exits" "$(get_walk_dimensions "$work_dir/walk-dim-dialog")"
make_case "$work_dir/walk-dim-save" 'onSuccess: async () => { await saveNote() }' src/cart/useNote.ts
expect_eq "dimension: an awaited save in a hook is exits, and a write in flight" "exits,in-flight" "$(get_walk_dimensions "$work_dir/walk-dim-save")"
make_case "$work_dir/walk-dim-save-no-outcome" 'const done = saveNote(note)' src/cart/useNote.ts
expect_eq "dimension: a save call nobody awaits is no exits, but still a write in flight" "in-flight" "$(get_walk_dimensions "$work_dir/walk-dim-save-no-outcome")"
make_case "$work_dir/walk-dim-await-load" 'const note = await loadNote()' src/cart/useNote.ts
expect_eq "dimension: an awaited load is no exits" "" "$(get_walk_dimensions "$work_dir/walk-dim-await-load")"
make_case "$work_dir/walk-dim-plain" 'const total = sum(prices)' src/cart/Total.tsx
expect_eq "dimension: plain code is no exits" "" "$(get_walk_dimensions "$work_dir/walk-dim-plain")"
make_case "$work_dir/walk-dim-list" '{items.map((item) => <li key={item.id}>{item.name}</li>)}' src/cart/Total.tsx
expect_eq "dimension: a mapped list is data-size, and a first use with no items" "data-size,first-use" "$(get_walk_dimensions "$work_dir/walk-dim-list")"
make_case "$work_dir/walk-dim-export" 'const rows = toCsv(orders)' src/cart/Total.tsx
expect_eq "dimension: an export is data-size" "data-size" "$(get_walk_dimensions "$work_dir/walk-dim-export")"
make_case "$work_dir/walk-dim-export-call" 'exportRows(orders)' src/cart/Total.tsx
expect_eq "dimension: exportRows( is data-size" "data-size" "$(get_walk_dimensions "$work_dir/walk-dim-export-call")"
make_case "$work_dir/walk-dim-exports" 'module.exports = total; export const sum = 1' src/cart/Total.tsx
expect_eq "dimension: exports and export const are not data-size" "" "$(get_walk_dimensions "$work_dir/walk-dim-exports")"
make_case "$work_dir/walk-dim-entry" 'const workspaceId = useWorkspaceStore().selectedWorkspaceId' src/cart/Duplicate.tsx
expect_eq "dimension: a read of the selected workspace is entry" "entry" "$(get_walk_dimensions "$work_dir/walk-dim-entry")"
make_case "$work_dir/walk-dim-entry-route" 'const { accountId } = useParams()' src/cart/Duplicate.tsx
expect_eq "dimension: a route parameter read is entry" "entry" "$(get_walk_dimensions "$work_dir/walk-dim-entry-route")"
make_case "$work_dir/walk-dim-inflight" 'const done = uploadAttachment(file)' src/cart/Attach.ts
expect_eq "dimension: an upload call is in-flight" "in-flight" "$(get_walk_dimensions "$work_dir/walk-dim-inflight")"
make_case "$work_dir/walk-dim-inflight-fetch" 'const response = fetch(url)' src/cart/Attach.ts
expect_eq "dimension: a fetch is in-flight" "in-flight" "$(get_walk_dimensions "$work_dir/walk-dim-inflight-fetch")"
make_case "$work_dir/walk-dim-first" 'const quoted = thread[thread.length - 1].body' src/cart/Reply.ts
expect_eq "dimension: a read of the last message is first-use" "first-use" "$(get_walk_dimensions "$work_dir/walk-dim-first")"
make_case "$work_dir/walk-dim-first-latest" 'const base = latestSnapshot.total' src/cart/Reply.ts
expect_eq "dimension: a read of the latest snapshot is first-use" "first-use" "$(get_walk_dimensions "$work_dir/walk-dim-first-latest")"
make_case "$work_dir/walk-dim-none" 'const total = items.length' src/cart/Total.tsx
expect_eq "dimension: plain logic varies along none" "" "$(get_walk_dimensions "$work_dir/walk-dim-none")"
expect_eq "dimension: plain logic still has its walk-item" "walk-item: src/cart/Total.tsx surface: browser" "$(select_topics_output "$work_dir/walk-dim-none" | grep '^walk-item:')"
make_case "$work_dir/walk-dim-script" 'padding: 4px; items.map(x)' tools/layout.sh
expect_eq "dimension: a script is not a UI file" "" "$(get_walk_dimensions "$work_dir/walk-dim-script")"

# select-topics and pass-size.sh decide "public path" with the same function: the signed-out
# reason appears exactly when pass-size.sh reports a public-path risk.
pass_size="$(dirname "$tests_dir")/scripts/pass-size.sh"
for walk_case in walk-branch-src-anonymous-view-ts walk-branch-src-portal-home-tsx walk-branch-src-orders-routes-ts walk-branch-src-routes-orders-ts walk-branch-src-guest-index-vue walk-route walk-skip walk-flag model-only walk-spec walk-asset walk-docs walk-script walk-controller walk-routes walk-vue walk-declared; do
  risk_verdict=$(bash "$pass_size" "$work_dir/$walk_case/review.diff" "$work_dir/$walk_case/changed-files.txt" "$work_dir/$walk_case/repo" | grep -c '^risk: public or guest path' || true)
  signed_out_reason=$(select_topics_output "$work_dir/$walk_case" | grep -c 'signed out included' || true)
  expect_eq "$walk_case: signed-out reason agrees with pass-size.sh's public-path risk" "$signed_out_reason" "$risk_verdict"
done

# A diff that only removes lines has no added line to read; select-topics still prints its topics.
mkdir -p "$work_dir/removal/repo"
printf 'app/models/order.rb\n' > "$work_dir/removal/changed-files.txt"
printf -- '--- a/app/models/order.rb\n+++ b/app/models/order.rb\n@@ -1 +0,0 @@\n-  def total = 0\n' > "$work_dir/removal/review.diff"
expect_eq "a diff with no added line still selects its topics" \
  "TOPICS=naming,clarity,structure,simplicity,rails,testing,correctness" "$(topics_for "$work_dir/removal")"

# --- one diff with every kind --------------------------------------------------
make_case "$work_dir/mixed" "import { useState } from 'react'" src/orders/Orders.tsx db/migrate/1_add_orders.rb
printf -- '--- a/x\n+++ b/x\n@@ -0,0 +1 @@\n+  placed_at: Time.current\n' >> "$work_dir/mixed/review.diff"
expect_eq "mixed: react, rails and datetime all run, in table order" \
  "TOPICS=naming,clarity,structure,simplicity,datetime,react,rails,testing,correctness,security,performance" "$(topics_for "$work_dir/mixed")"

# --- later rounds: the always-run topics follow the delta -----------------------
later_topics_for() {
  bash "$select_topics" --later-round "$1/review.diff" "$1/changed-files.txt" "$1/repo" | sed -n 1p
}
later_output_for() {
  bash "$select_topics" --later-round "$1/review.diff" "$1/changed-files.txt" "$1/repo"
}

# One changed line in a test file: only the testing topic.
mkdir -p "$work_dir/later-test/repo"
printf 'src/cart.test.ts\n' > "$work_dir/later-test/changed-files.txt"
printf -- '--- a/src/cart.test.ts\n+++ b/src/cart.test.ts\n@@ -3 +3 @@\n-  expect(total).toBeGreaterThan(0)\n+  expect(total).toBe(3)\n' > "$work_dir/later-test/review.diff"
later_test_output=$(later_output_for "$work_dir/later-test")
expect_eq "later round, tests only: just testing runs" "TOPICS=testing" "$(printf '%s\n' "$later_test_output" | sed -n 1p)"
expect_contains "later round, tests only: the skipped topics say why" "correctness: N/A (later round: every changed file is a test, nothing for correctness to grade)" "$later_test_output"
expect_contains "later round, tests only: the round line names the case" "round: later, tests only" "$later_test_output"
expect_eq "round 1 on the same delta still runs every always topic" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness" "$(topics_for "$work_dir/later-test")"
expect_not_contains "round 1 prints no round line" "round:" "$(select_topics_output "$work_dir/later-test")"

# A test file that adds date code still gets the datetime topic: trigger topics keep their triggers.
mkdir -p "$work_dir/later-test-date/repo"
printf 'src/cart.test.ts\n' > "$work_dir/later-test-date/changed-files.txt"
printf -- '--- a/src/cart.test.ts\n+++ b/src/cart.test.ts\n@@ -3 +3 @@\n-  const at = 1\n+  const at = new Date(0)\n' > "$work_dir/later-test-date/review.diff"
expect_eq "later round, tests only: a trigger topic still runs on its trigger" "TOPICS=datetime,testing" "$(later_topics_for "$work_dir/later-test-date")"

# A test and a source file together: the full set.
make_case "$work_dir/later-mixed" '  def total = items.sum(&:price)' app/models/order.rb spec/models/order_spec.rb
expect_eq "later round, source and test: every always topic runs" \
  "TOPICS=naming,clarity,structure,simplicity,rails,testing,correctness,security,performance" "$(later_topics_for "$work_dir/later-mixed")"
expect_not_contains "later round, full delta: no round line" "round:" "$(later_output_for "$work_dir/later-mixed")"

# Renames only: just naming.
mkdir -p "$work_dir/later-rename/repo"
printf 'src/cart.ts\n' > "$work_dir/later-rename/changed-files.txt"
printf -- '--- a/src/cart.ts\n+++ b/src/cart.ts\n@@ -1,2 +1,2 @@\n-const cartTotal = sum(items)\n-export default cartTotal\n+const orderTotal = sum(items)\n+export default orderTotal\n' > "$work_dir/later-rename/review.diff"
later_rename_output=$(later_output_for "$work_dir/later-rename")
expect_eq "later round, renames only: just naming runs" "TOPICS=naming" "$(printf '%s\n' "$later_rename_output" | sed -n 1p)"
expect_contains "later round, renames only: the round line names the case" "round: later, renames only" "$later_rename_output"

# A rename beside a changed line is not renames only.
printf -- '--- a/src/cart.ts\n+++ b/src/cart.ts\n@@ -1,2 +1,3 @@\n-const cartTotal = sum(items)\n-export default cartTotal\n+const orderTotal = sum(items)\n+export default orderTotal\n+log(orderTotal)\n' > "$work_dir/later-rename/review.diff"
expect_eq "later round, a rename plus a new line: the full set" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness,security,performance" "$(later_topics_for "$work_dir/later-rename")"
printf -- '--- a/src/cart.ts\n+++ b/src/cart.ts\n@@ -1,3 +1,2 @@\n-const cartTotal = sum(items)\n-export default cartTotal\n-log(cartTotal)\n+const orderTotal = sum(items)\n+export default orderTotal\n' > "$work_dir/later-rename/review.diff"
expect_eq "later round, a rename plus a removed line: the full set" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness,security,performance" "$(later_topics_for "$work_dir/later-rename")"
printf -- '--- a/src/cart.ts\n+++ b/src/cart.ts\n@@ -1 +1 @@\n-const cartTotal = sum(items)\n+const cartTotal = sum(items, 2)\n' > "$work_dir/later-rename/review.diff"
expect_eq "later round, a changed argument is not a rename: the full set" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness,security,performance" "$(later_topics_for "$work_dir/later-rename")"

# A rename in one hunk and a removed line in another is not renames only.
printf -- '--- a/src/cart.ts\n+++ b/src/cart.ts\n@@ -1 +1 @@\n-const cartTotal = sum(items)\n+const orderTotal = sum(items)\n@@ -9,2 +9 @@\n-log(cartTotal)\n keep()\n' > "$work_dir/later-rename/review.diff"
expect_eq "later round, a rename hunk plus a removal hunk: the full set" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness,security,performance" "$(later_topics_for "$work_dir/later-rename")"

# An empty delta has nothing to narrow by: the full set.
: > "$work_dir/later-empty.diff"; : > "$work_dir/later-empty.txt"
expect_eq "later round, an empty delta: the full set" \
  "TOPICS=naming,clarity,structure,simplicity,testing,correctness" "$(bash "$select_topics" --later-round "$work_dir/later-empty.diff" "$work_dir/later-empty.txt" "$work_dir/ruby/repo" | sed -n 1p)"

# --- AI: one "not code" list, and the triggers that read code -------------------
# Writes <diff-text> (printf escapes expanded) as the diff of <path> in <case-dir>.
make_raw_case() {
  mkdir -p "$1/repo"
  printf '%s\n' "$2" > "$1/changed-files.txt"
  printf -- '--- a/%s\n+++ b/%s\n%b' "$2" "$2" "$3" > "$1/review.diff"
}
get_topic_line() { select_topics_output "$1" | grep "^$2: "; }

# shellcheck disable=SC2016 # literal diff or source text, not an expansion
make_raw_case "$work_dir/ai-heredoc" tests/t.sh '@@ -0,0 +1,5 @@\n+cat > "$dir/x.ts" <<'"'"'EOF'"'"'\n+import { format } from "date-fns"\n+EOF\n+echo done\n'
expect_contains "AI: a date-fns import inside a shell heredoc: datetime N/A" "datetime: N/A" "$(get_topic_line "$work_dir/ai-heredoc" datetime)"
make_raw_case "$work_dir/ai-heredoc-tabs" tests/t.sh '@@ -0,0 +1,4 @@\n+\tcat <<-END\n+\tconst at = new Date()\n+\tEND\n+const later = new Date()\n'
expect_contains "AI: a line after a <<- heredoc closes is read again: datetime runs" "datetime: run (an added line has date or time code: const later = new Date())" "$(get_topic_line "$work_dir/ai-heredoc-tabs" datetime)"
# shellcheck disable=SC2016 # literal diff or source text, not an expansion
make_raw_case "$work_dir/ai-herestring" tests/t.sh '@@ -0,0 +1,2 @@\n+read -r x <<< "$y"\n+stamp=$(date -u +%%s); at=new Date()\n'
expect_contains "AI: a here-string is not a heredoc: datetime runs" "datetime: run" "$(get_topic_line "$work_dir/ai-herestring" datetime)"
make_case "$work_dir/ai-date-source" 'import { format } from "date-fns"' src/orders/format.ts
expect_contains "AI: the same import in real source: datetime runs" "datetime: run" "$(get_topic_line "$work_dir/ai-date-source" datetime)"
make_case "$work_dir/ai-date-fixture" 'import { format } from "date-fns"' plugins/x/tests/sweeps/dates/repo/src/a.ts
expect_contains "AI: the same import in a sweep fixture repo: datetime N/A" "datetime: N/A" "$(get_topic_line "$work_dir/ai-date-fixture" datetime)"
make_case "$work_dir/ai-i18n-prose" "Call t('orders.title') to translate." docs/i18n.md
expect_contains "AI: a translation call in prose: i18n N/A" "i18n: N/A" "$(get_topic_line "$work_dir/ai-i18n-prose" i18n)"

make_case "$work_dir/ai-command" '    subject = "Re: #{inbound_message.subject}"' app/commands/inbound/reply.rb
expect_contains "AI: a command building a reply subject from an inbound message: security runs" "security: run (app/commands/inbound/reply.rb adds code" "$(get_topic_line "$work_dir/ai-command" security)"
expect_contains "AI: the same command: performance runs" "performance: run (app/commands/inbound/reply.rb adds code)" "$(get_topic_line "$work_dir/ai-command" performance)"
make_case "$work_dir/ai-unknown-ext" 'run = 1' tools/build.zig
expect_contains "AI: an unknown extension is code: security runs (fails safe)" "security: run" "$(get_topic_line "$work_dir/ai-unknown-ext" security)"
# shellcheck disable=SC2016 # literal diff or source text, not an expansion
make_case "$work_dir/ai-workflow" 'run: echo "${{ github.event.issue.title }}"' .github/workflows/ci.yml
expect_contains "AI: a CI workflow is code: security runs" "security: run (.github/workflows/ci.yml adds code" "$(get_topic_line "$work_dir/ai-workflow" security)"
make_case "$work_dir/ai-not-code" 'x: 1' docs/guide.md config/settings.yml data/rows.csv notes.txt package-lock.json public/locales/en/a.json public/logo.svg plugins/x/tests/lookups/a/repo/app/c.rb
expect_contains "AI: prose, data, lockfiles, locale files, images and fixtures only: security N/A" "security: N/A (no non-test file adds code" "$(get_topic_line "$work_dir/ai-not-code" security)"
expect_contains "AI: the same: performance N/A" "performance: N/A" "$(get_topic_line "$work_dir/ai-not-code" performance)"
make_case "$work_dir/ai-spec-only" '  expect(total).to eq(3)' spec/models/order_spec.rb
expect_contains "AI: a spec alone: performance N/A" "performance: N/A" "$(get_topic_line "$work_dir/ai-spec-only" performance)"

for type_case in 'const order = data as Order' 'function load(raw: any) {}' '// @ts-ignore' 'const id = user!.id'; do
  type_dir="$work_dir/ai-type-$RANDOM$RANDOM"
  make_case "$type_dir" "$type_case" src/orders/load.ts
  expect_contains "AI: type-safety runs on: $type_case" "type-safety: run" "$(get_topic_line "$type_dir" type-safety)"
done
make_case "$work_dir/ai-type-ruby" 'value = T.unsafe(order).total' app/models/order.rb
expect_contains "AI: type-safety runs on a Sorbet T.unsafe" "type-safety: run" "$(get_topic_line "$work_dir/ai-type-ruby" type-safety)"
for clean_case in "import * as React from 'react'" "import { format as formatDate } from 'date-fns'" 'if (a !== b) return total'; do
  type_dir="$work_dir/ai-type-clean-$RANDOM$RANDOM"
  make_case "$type_dir" "$clean_case" src/orders/load.ts
  expect_contains "AI: type-safety N/A on: $clean_case" "type-safety: N/A" "$(get_topic_line "$type_dir" type-safety)"
done
make_case "$work_dir/ai-type-bang" '  expect(order.save!).to be(true)' app/models/order.rb
expect_contains "AI: a Ruby bang method is no non-null assertion: type-safety N/A" "type-safety: N/A" "$(get_topic_line "$work_dir/ai-type-bang" type-safety)"
# shellcheck disable=SC2016 # literal diff or source text, not an expansion
make_case "$work_dir/ai-type-prose" 'Never write `x as any`.' docs/types.md
expect_contains "AI: a cast in prose: type-safety N/A" "type-safety: N/A" "$(get_topic_line "$work_dir/ai-type-prose" type-safety)"

for error_case in '  rescue ActiveRecord::RecordNotFound => e' '  raise ArgumentError, "no order"'; do
  error_dir="$work_dir/ai-error-$RANDOM$RANDOM"
  make_case "$error_dir" "$error_case" app/services/pricing.rb
  expect_contains "AI: error-handling runs on: $error_case" "error-handling: run" "$(get_topic_line "$error_dir" error-handling)"
done
make_case "$work_dir/ai-error-js" '  } catch (error) {' src/orders/load.ts
expect_contains "AI: error-handling runs on a catch" "error-handling: run" "$(get_topic_line "$work_dir/ai-error-js" error-handling)"
make_case "$work_dir/ai-error-comment" '  # try the cached total first' app/services/pricing.rb
expect_contains "AI: a comment line: error-handling N/A" "error-handling: N/A" "$(get_topic_line "$work_dir/ai-error-comment" error-handling)"
make_case "$work_dir/ai-error-plain" '  def total = items.sum(&:price)' app/services/pricing.rb
expect_contains "AI: plain code: error-handling N/A" "error-handling: N/A" "$(get_topic_line "$work_dir/ai-error-plain" error-handling)"

for manifest in package.json Gemfile Gemfile.lock pnpm-lock.yaml go.mod services/api/Cargo.toml; do
  manifest_dir="$work_dir/ai-deps-$RANDOM$RANDOM"
  make_case "$manifest_dir" '"left-pad": "1.3.0"' "$manifest"
  expect_contains "AI: dependencies runs on $manifest" "dependencies: run ($manifest)" "$(get_topic_line "$manifest_dir" dependencies)"
done
make_case "$work_dir/ai-deps-none" 'x = 1' src/package.ts
expect_contains "AI: no manifest changed: dependencies N/A" "dependencies: N/A" "$(get_topic_line "$work_dir/ai-deps-none" dependencies)"
make_case "$work_dir/ai-deps-fixture" '{}' plugins/x/tests/sweeps/a/repo/package.json
expect_contains "AI: a manifest in a fixture repo: dependencies N/A" "dependencies: N/A" "$(get_topic_line "$work_dir/ai-deps-fixture" dependencies)"

# --- usage errors -------------------------------------------------------------
check_status() {
  local label=$1 expected=$2 status
  shift 2
  set +e
  bash "$select_topics" "$@" >/dev/null 2>&1
  status=$?
  set -e
  expect_eq "$label" "$expected" "$status"
}
check_status "usage: no arguments exits 2" 2
check_status "usage: a missing diff exits 2" 2 "$work_dir/none.diff" "$work_dir/ruby/changed-files.txt"
check_status "usage: a missing file list exits 2" 2 "$work_dir/ruby/review.diff" "$work_dir/none.txt"

finish

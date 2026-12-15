#!/usr/bin/env bash
# Tests scripts/wheel-leads.sh (kc-reviewer:skeptic, L13): from a diff it prints where to look for what already does the
# job: the routes of the resource the diff touches, files with similar names, and the project's libraries. An id
# filter added to a list while a show route exists leads to that route; a new date helper leads to the date library;
# a new modal leads to the UI library and the file of the same name. Real repos in a temp folder.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
wheel_leads="$(dirname "$tests_dir")/scripts/wheel-leads.sh"

repo=$work_dir/shop
mkdir -p "$repo"
git init -q -b main "$repo"
write() { mkdir -p "$(dirname "$1")"; cat > "$1"; }
commit_all() { git -C "$repo" add -A; run_git_in "$repo" commit -q -m "$1"; }

write "$repo/config/routes.rb" <<'EOF'
Rails.application.routes.draw do
  resources :emails, only: [:index, :show]
  resources :orders
end
EOF
write "$repo/app/controllers/emails_controller.rb" <<'EOF'
class EmailsController
  def index
    render json: Email.all
  end
  def show
    render json: Email.find(params[:id])
  end
end
EOF
write "$repo/package.json" <<'EOF'
{
  "name": "storefront",
  "dependencies": {
    "date-fns": "^3.0.0",
    "@acme/ui": "^1.0.0"
  },
  "devDependencies": {
    "jest": "^29.0.0"
  }
}
EOF
write "$repo/Gemfile" <<'EOF'
source 'https://rubygems.org'
gem 'rails'
gem "pundit"
EOF
write "$repo/packages/ui/src/Modal.tsx" <<'EOF'
export const Modal = () => null
EOF
write "$repo/src/lib/dateRange.ts" <<'EOF'
export const dateRange = () => 1
EOF
commit_all base

# An id filter added to a list endpoint while a show route exists.
write "$repo/app/controllers/emails_controller.rb" <<'EOF'
class EmailsController
  def index
    scope = Email.all
    scope = scope.where(id: params[:id]) if params[:id]
    render json: scope
  end
  def show
    render json: Email.find(params[:id])
  end
end
EOF
commit_all "id filter"
git -C "$repo" diff HEAD~1 HEAD > "$work_dir/filter.diff"
filter_out=$(cd "$repo" && bash "$wheel_leads" "$work_dir/filter.diff" .)
expect_contains "the resource the diff touches is named" "resource email" "$filter_out"
expect_contains "the route file line for that resource is a lead" "route config/routes.rb: 2:" "$(printf '%s\n' "$filter_out" | sed -E 's/^(route [^:]+:)([0-9]+):/\1 \2:/')"
expect_contains "the show route is in the leads" "resources :emails, only: [:index, :show]" "$filter_out"
expect_contains "the project's libraries are leads" "library date-fns" "$filter_out"
expect_contains "a Gemfile library is a lead" "library pundit" "$filter_out"
expect_contains "a dev dependency is a lead" "library jest" "$filter_out"
expect_eq "the package name is not a library" "" "$(printf '%s\n' "$filter_out" | grep -F 'library storefront' || true)"

# A new date helper while the project has a date library and a date file.
write "$repo/src/utils/formatDate.ts" <<'EOF'
export function formatDate(value: Date) {
  return value.toISOString().slice(0, 10)
}
EOF
commit_all "date helper"
git -C "$repo" diff HEAD~1 HEAD > "$work_dir/date.diff"
date_out=$(cd "$repo" && bash "$wheel_leads" "$work_dir/date.diff" .)
expect_contains "a new date helper leads to the date library" "library date-fns" "$date_out"
expect_contains "a new date helper leads to a file named for dates" "similar src/lib/dateRange.ts" "$date_out"
expect_contains "the stems come from the file and the function name" "resource date" "$date_out"
expect_eq "the new file itself is not a similar file" "" "$(printf '%s\n' "$date_out" | grep -F 'similar src/utils/formatDate.ts' || true)"

# A new modal while the UI library has one.
write "$repo/src/components/Modal.tsx" <<'EOF'
export const Modal = () => null
EOF
commit_all "modal"
git -C "$repo" diff HEAD~1 HEAD > "$work_dir/modal.diff"
modal_out=$(cd "$repo" && bash "$wheel_leads" "$work_dir/modal.diff" .)
expect_contains "a new modal leads to the library's modal" "similar packages/ui/src/Modal.tsx" "$modal_out"
expect_contains "a new modal leads to the UI library" "library @acme/ui" "$modal_out"

# A genuinely new job still lists the libraries and prints no route.
write "$repo/src/lib/checksum.ts" <<'EOF'
export const checksum = (text: string) => text.length
EOF
commit_all "checksum"
git -C "$repo" diff HEAD~1 HEAD > "$work_dir/new.diff"
new_out=$(cd "$repo" && bash "$wheel_leads" "$work_dir/new.diff" .)
expect_eq "a new job has no route lead" "" "$(printf '%s\n' "$new_out" | grep -E '^(route|similar) ' || true)"
expect_contains "a new job still lists the libraries" "library date-fns" "$new_out"
expect_eq "the diff on stdin lists the same" "$new_out" "$(cd "$repo" && bash "$wheel_leads" - . < "$work_dir/new.diff")"

set +e
bash "$wheel_leads" > /dev/null 2>&1; no_args=$?
set -e
expect_eq "no arguments: exit 2" 2 "$no_args"
finish

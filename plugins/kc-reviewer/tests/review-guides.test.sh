#!/usr/bin/env bash
# Tests scripts/review-guides.sh: the project-conventions topic (§X1) grades every review guidance
# file that applies to a diff: .claude/review-conventions.md, and review.md or review-*.md in any case,
# at the root and in each folder holding a changed file or above one; unrelated files are ignored.
set -euo pipefail

tests_dir=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=lib/harness.sh
. "$tests_dir/lib/harness.sh"
review_guides="$(dirname "$tests_dir")/scripts/review-guides.sh"

repo=$work_dir/repo
mkdir -p "$repo/.claude" "$repo/shop/orders/refunds" "$repo/storefront" "$repo/docs"
touch "$repo/.claude/review-conventions.md" \
  "$repo/REVIEW.md" "$repo/review-security.md" \
  "$repo/shop/Review.md" "$repo/shop/orders/review-orders.md" "$repo/shop/orders/refunds/refund.rb" \
  "$repo/storefront/review.md" "$repo/docs/review.md" \
  "$repo/preview.md" "$repo/review.txt" "$repo/shop/reviewer.md" "$repo/shop/my-review.md"
printf 'shop/orders/refunds/refund.rb\n' > "$work_dir/changed.txt"

expected="$work_dir/expected.txt"
printf '%s\n' .claude/review-conventions.md REVIEW.md review-security.md shop/Review.md shop/orders/review-orders.md > "$expected"
bash "$review_guides" "$work_dir/changed.txt" "$repo" > "$work_dir/actual.txt"
expect_file "§X1 working tree: root and nested guides, any case, nearest last; untouched folders and other names ignored" "$expected" "$work_dir/actual.txt"

run_git_in "$repo" init -q
run_git_in "$repo" add -A
run_git_in "$repo" commit -q -m guides
head_sha=$(run_git_in "$repo" rev-parse HEAD)
rm "$repo/shop/Review.md"
bash "$review_guides" "$work_dir/changed.txt" "$repo" "$head_sha" > "$work_dir/actual-ref.txt"
expect_file "at a ref: reads the commit, not the working tree" "$expected" "$work_dir/actual-ref.txt"

printf 'shop/gone/old.rb\nshop/orders/refunds/refund.rb\n' > "$work_dir/deleted.txt"
expect_file "a folder the diff deleted lists nothing and stops nothing" "$expected" <(bash "$review_guides" "$work_dir/deleted.txt" "$repo" "$head_sha")
# shop/Review.md was removed from the working tree above, so it is not listed here.
expect_eq "a folder the diff deleted, in the working tree" "$(grep -vx shop/Review.md "$expected")" "$(bash "$review_guides" "$work_dir/deleted.txt" "$repo")"

printf 'README.md\n' > "$work_dir/root-only.txt"
expect_eq "a root-level change sees only the root guides" ".claude/review-conventions.md
REVIEW.md
review-security.md" "$(bash "$review_guides" "$work_dir/root-only.txt" "$repo")"

repo_without_guides=$work_dir/repo-without-guides
mkdir -p "$repo_without_guides/src"
touch "$repo_without_guides/src/app.js" "$repo_without_guides/reviews.md"
printf 'src/app.js\n' > "$work_dir/no-guides-changed.txt"
expect_eq "a repo with no guide prints nothing" "" "$(bash "$review_guides" "$work_dir/no-guides-changed.txt" "$repo_without_guides")"

set +e
bash "$review_guides" > /dev/null 2>&1
usage_status=$?
set -e
expect_eq "no arguments is a usage error" 2 "$usage_status"

finish

#!/usr/bin/env bash
# A small shop repo on a feature branch with a GitHub remote, so a review request names something
# that exists. The case grades only whether the review skill is loaded; no pull request is reachable.
set -euo pipefail

git init -q -b main
git config user.email eval@example.com
git config user.name "Eval Fixture"
git remote add origin https://github.com/shop/storefront.git
mkdir -p src
cat > src/total.ts <<'TS'
export const getOrderTotal = (prices: number[]): number => prices.reduce((sum, price) => sum + price, 0)
TS
git add -A
git commit -q -m "Add order total"
git checkout -q -b abc-123-order-discount
cat > src/total.ts <<'TS'
export const getOrderTotal = (prices: number[], discount = 0): number =>
  prices.reduce((sum, price) => sum + price, 0) - discount
TS
git add -A
git commit -q -m "ABC-123: take a discount off the order total"

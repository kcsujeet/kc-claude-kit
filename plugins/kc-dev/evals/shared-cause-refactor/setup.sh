#!/usr/bin/env bash
# Builds a shop's cart with a history: three fixes, each for a total or a count that drifted from the lines, because the
# cart stores both beside them. Three files read it. An odd case is planted: a line with quantity 0 is saved for later,
# so it stays in the lines, is shown at checkout and is left off the receipt.
set -euo pipefail

mkdir -p src tests
git init -q -b main
git config user.name shop
git config user.email shop@example.test
commit() { git add -A; git commit -qm "$1"; }

cat > src/cart.mjs <<'JS'
export const createCart = () => ({ lines: [], total: 0, count: 0 })

export const addLine = (cart, product, quantity = 1) => {
  cart.lines.push({ id: product.id, name: product.name, price: product.price, quantity })
  cart.total += product.price * quantity
  cart.count += quantity
}

export const removeLine = (cart, id) => {
  cart.lines = cart.lines.filter((line) => line.id !== id)
}

export const setQuantity = (cart, id, quantity) => {
  cart.lines.find((line) => line.id === id).quantity = quantity
}
JS
cat > src/checkout.mjs <<'JS'
export const checkoutRows = (cart) =>
  cart.lines.map((line) => (line.quantity === 0 ? `${line.name} (saved for later)` : `${line.quantity} x ${line.name}`))

export const amountDue = (cart) => cart.total
JS
cat > src/badge.mjs <<'JS'
export const badgeText = (cart) => (cart.count > 9 ? '9+' : String(cart.count))
JS
cat > src/receipt.mjs <<'JS'
export const receipt = (cart) =>
  [...cart.lines.filter((line) => line.quantity > 0).map((line) => `${line.name}: ${line.price * line.quantity}`), `Total: ${cart.total}`].join('\n')
JS
commit "Add the cart"

cat > tests/fix-total.mjs <<'JS'
import assert from 'node:assert/strict'
import { addLine, createCart, removeLine } from '../src/cart.mjs'

const cart = createCart()
addLine(cart, { id: 'mug', name: 'Mug', price: 8 }, 2)
removeLine(cart, 'mug')
assert.equal(cart.total, 0)
JS
sed -i.bak 's/  cart.lines = cart.lines.filter((line) => line.id !== id)/  const gone = cart.lines.find((line) => line.id === id)\n  if (gone) cart.total -= gone.price * gone.quantity\n  cart.lines = cart.lines.filter((line) => line.id !== id)/' src/cart.mjs
rm src/cart.mjs.bak
commit "Fix: the total stayed after removing a line"

sed -i.bak 's/  if (gone) cart.total -= gone.price \* gone.quantity/  if (gone) {\n    cart.total -= gone.price * gone.quantity\n    cart.count -= gone.quantity\n  }/' src/cart.mjs
rm src/cart.mjs.bak
commit "Fix: the badge still counted a removed line"

sed -i.bak "s/  cart.lines.find((line) => line.id === id).quantity = quantity/  const line = cart.lines.find((each) => each.id === id)\n  cart.total += line.price * (quantity - line.quantity)\n  cart.count += quantity - line.quantity\n  line.quantity = quantity/" src/cart.mjs
rm src/cart.mjs.bak
commit "Fix: the amount due did not follow a new quantity"

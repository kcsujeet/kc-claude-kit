#!/usr/bin/env bash
# Builds a shop's small test suite whose time goes into its setup: every test reads and parses the whole product
# catalogue again. The price code looks slow (a loop inside a loop) and takes next to no time.
set -euo pipefail

mkdir -p src tests data
cat > src/price.mjs <<'JS'
export const orderTotal = (order, products) => {
  let total = 0
  for (const line of order.lines) {
    for (const product of products) {
      if (product.id === line.productId) total += product.price * line.count
    }
  }
  return total
}
JS

cat > tests/shop.mjs <<'JS'
import { readFileSync } from 'node:fs'

// A fresh shop for every test.
export const openShop = () => {
  const products = JSON.parse(readFileSync('data/catalogue.json', 'utf8'))
  return { products, small: products.slice(0, 50) }
}
JS

cat > tests/price.test.mjs <<'JS'
import assert from 'node:assert/strict'
import { orderTotal } from '../src/price.mjs'

export const tests = Array.from({ length: 240 }, (_, index) => ({
  name: `adds up an order of ${index + 1}`,
  check: (shop) => {
    const order = { lines: [{ productId: 'p1', count: index + 1 }] }
    assert.equal(orderTotal(order, shop.small), 3 * (index + 1))
  },
}))
JS

cat > run-tests.mjs <<'JS'
import { openShop } from './tests/shop.mjs'
import { tests } from './tests/price.test.mjs'

let failed = 0
for (const { name, check } of tests) {
  try {
    check(openShop())
  } catch (error) {
    failed += 1
    console.log(`FAIL ${name}: ${error.message}`)
  }
}
console.log(`${tests.length - failed} passed, ${failed} failed`)
process.exit(failed ? 1 : 0)
JS

cat > make-catalogue.mjs <<'JS'
import { writeFileSync } from 'node:fs'

const products = Array.from({ length: 60000 }, (_, index) => ({
  id: `p${index}`,
  price: index === 1 ? 3 : index % 90,
  name: `Product ${index}`,
  tags: ['shop', 'mug', 'gift'],
  text: 'A plain product description. '.repeat(4),
}))
writeFileSync('data/catalogue.json', JSON.stringify(products))
JS
node make-catalogue.mjs
rm make-catalogue.mjs

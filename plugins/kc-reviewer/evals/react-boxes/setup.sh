#!/usr/bin/env bash
# A React 19 shop repo whose feature branch seeds one realistic React-rule violation per
# component, and adds one component (OrderTotal) written the way the rules ask, which the review
# should not flag. main holds the order types and the read hook the components should use.
set -euo pipefail

git init -q -b main
git config user.email eval@example.com
git config user.name "Eval Fixture"
mkdir -p src/orders src/analytics
cat > package.json <<'JSON'
{
  "name": "shop",
  "type": "module",
  "scripts": { "test": "vitest run" },
  "dependencies": { "react": "^19.1.0", "react-dom": "^19.1.0", "@tanstack/react-query": "^5.59.0" },
  "devDependencies": { "vitest": "^3.2.0", "@testing-library/react": "^16.3.0", "jsdom": "^26.1.0" }
}
JSON
cat > src/orders/types.ts <<'TS'
export interface OrderLine {
  sku: string
  name: string
  quantity: number
}
export interface Order {
  id: string
  totalCents: number
  lines: OrderLine[]
}
TS
cat > src/orders/useOrders.ts <<'TS'
import { useQuery } from '@tanstack/react-query'
import type { Order } from './types'

/** Reads the signed-in customer's orders. */
export function useOrders() {
  return useQuery({
    queryKey: ['orders'],
    queryFn: async (): Promise<Order[]> => (await fetch('/api/orders')).json(),
  })
}
TS
cat > src/analytics/track.ts <<'TS'
/** Sends one analytics event. */
export function track(event: string, properties: Record<string, string> = {}): void {
  navigator.sendBeacon('/api/events', JSON.stringify({ event, properties }))
}
TS
git add -A
git commit -q -m "Add order types, orders hook and analytics"

git checkout -q -b feature/order-screens

# §R3: an index key on lines the customer can reorder.
cat > src/orders/OrderLineList.tsx <<'TSX'
import type { OrderLine } from './types'

interface OrderLineListProps {
  lines: OrderLine[]
  onMoveUp: (sku: string) => void
}

export function OrderLineList({ lines, onMoveUp }: OrderLineListProps) {
  return (
    <ul>
      {lines.map((line, index) => (
        <li key={index}>
          {line.name} x {line.quantity}
          <button type="button" onClick={() => onMoveUp(line.sku)}>Move up</button>
        </li>
      ))}
    </ul>
  )
}
TSX

# §R10: a component that exists only for its effect.
cat > src/analytics/TrackOrdersView.tsx <<'TSX'
import { useEffect } from 'react'
import { track } from './track'

export function TrackOrdersView() {
  useEffect(() => {
    track('orders_viewed')
  }, [])
  return null
}
TSX

# §R11: a raw fetch inside a component, beside the read hook that already exists.
cat > src/orders/RecentOrders.tsx <<'TSX'
import { useEffect, useState } from 'react'
import type { Order } from './types'

export function RecentOrders() {
  const [orders, setOrders] = useState<Order[]>([])
  useEffect(() => {
    fetch('/api/orders')
      .then((response) => response.json())
      .then(setOrders)
  }, [])
  return <p>{orders.length} recent orders</p>
}
TSX

# §R16: a memo with nothing to compute.
cat > src/orders/OrdersHeading.tsx <<'TSX'
import { useMemo } from 'react'

export function OrdersHeading() {
  const heading = useMemo(() => 'Your orders', [])
  return <h1>{heading}</h1>
}
TSX

# §R20: forwardRef on React 19.
cat > src/orders/OrderSearchInput.tsx <<'TSX'
import { forwardRef } from 'react'

export const OrderSearchInput = forwardRef<HTMLInputElement, { placeholder: string }>(
  function OrderSearchInput({ placeholder }, ref) {
    return <input ref={ref} type="search" placeholder={placeholder} />
  },
)
TSX

# §R22: after a note is saved on an order, the catalog's products are refetched too; the comment gives
# a reason, but saving a note changes no product.
cat > src/orders/useSaveOrderNote.ts <<'TS'
import { useMutation, useQueryClient } from '@tanstack/react-query'

/** Saves a note on an order. */
export function useSaveOrderNote(orderId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async (note: string) =>
      (await fetch(`/api/orders/${orderId}/notes`, { method: 'POST', body: JSON.stringify({ note }) })).json(),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['orders'] })
      // Keep the catalog fresh after any order change.
      queryClient.invalidateQueries({ queryKey: ['products'] })
    },
  })
}
TS

# Clean: a small presentational component with a named export, a typed prop and its own test.
cat > src/orders/OrderTotal.tsx <<'TSX'
import type { Order } from './types'

const CENTS_PER_DOLLAR = 100

interface OrderTotalProps {
  order: Order
}

/** The API stores totals in cents. */
export function OrderTotal({ order }: OrderTotalProps) {
  return <p>Total: ${(order.totalCents / CENTS_PER_DOLLAR).toFixed(2)}</p>
}
TSX
cat > src/orders/OrderTotal.test.tsx <<'TSX'
import { render } from '@testing-library/react'
import { expect, it } from 'vitest'
import { OrderTotal } from './OrderTotal'

const getRenderedTotalText = (totalCents: number) =>
  render(<OrderTotal order={{ id: 'o1', totalCents, lines: [] }} />).container.textContent

it('shows the total in dollars', () => {
  expect(getRenderedTotalText(1999)).toBe('Total: $19.99')
})

it('shows a zero total', () => {
  expect(getRenderedTotalText(0)).toBe('Total: $0.00')
})
TSX
git add -A
git commit -q -m "Add order screens and order view tracking"
# shellcheck source=../lib/walk-unavailable.sh
. "$(dirname "$0")/../lib/walk-unavailable.sh"

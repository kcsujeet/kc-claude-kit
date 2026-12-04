#!/usr/bin/env bash
# A shop repo whose feature branch makes eleven changes (one of them for §B4, four for §B2 first use, §B16 in-flight write, §B19 and §B20), each with one correctness-rule violation a
# review should flag, and adds one unit (getPriceRange) that handles its edge cases, which it should
# not flag. main holds the code two of the changes edit.
set -euo pipefail

git init -q -b main
# shellcheck source=../lib/fixture-surfaces.sh
. "$(dirname "$0")/../lib/fixture-surfaces.sh"
git config user.email eval@example.com
git config user.name "Eval Fixture"
mkdir -p src/customers src/catalog
cat > src/customers/types.ts <<'TS'
export interface Address {
  line1: string
  city: string
}
export interface Customer {
  id: string
  name: string
  shippingAddress: Address
}
TS
cat > src/customers/greeting.ts <<'TS'
import type { Customer } from './types'

export function greeting(customer: Customer): string {
  return `Hello, ${customer.name || 'there'}`
}
TS
cat > src/customers/label.ts <<'TS'
import type { Customer } from './types'

export function shippingLabel(customer: Customer): string {
  return `${customer.name}\n${customer.shippingAddress.line1}\n${customer.shippingAddress.city}`
}
TS
cat > src/catalog/types.ts <<'TS'
export interface Product {
  id: string
  name: string
  price: number
  archived: boolean
  ratings: number[]
}
export interface Order {
  id: string
  productId: string
  status: 'open' | 'shipped' | 'cancelled' | 'refunded'
}
TS
mkdir -p src/notifications src/team
cat > src/catalog/tax.ts <<'TS'
/** Tax owed on an order's line totals, in cents. */
export function getTax(lineTotalsCents: number[], ratePercent: number): number {
  const total = lineTotalsCents.reduce((sum, cents) => sum + cents, 0)
  return Math.round((total * ratePercent) / 100)
}
TS
cat > src/notifications/signature.ts <<'TS'
export interface NotificationSettings {
  shopName: string
  signature: string
}

/** The sign-off on order emails: the shop's own text, or the shop's name when it is left blank. */
export function getSignature(settings: NotificationSettings): string {
  return settings.signature.trim() || settings.shopName
}
TS
cat > src/team/users.ts <<'TS'
export interface TeamUser {
  id: string
  name: string
  deactivatedAt: string | null
}

/** Who an order can be assigned to: deactivated users are left out. */
export function getAssignableUsers(users: TeamUser[]): TeamUser[] {
  return users.filter((user) => user.deactivatedAt === null)
}
TS
printf '{ "name": "shop", "type": "module", "scripts": { "test": "vitest run" } }\n' > package.json
git add -A
git commit -q -m "Add customers and catalog"

git checkout -q -b feature/catalog-and-addresses

# §B4: main fixes tax rounding after this branch was cut; the branch edits the same file, and its
# merge of main keeps the branch's copy of the file, so the fix is gone while the merge ran clean.
git checkout -q main
cat > src/catalog/tax.ts <<'TS'
/** Tax owed on an order's line totals, in cents. */
export function getTax(lineTotalsCents: number[], ratePercent: number): number {
  // Round per line, as the invoice shows each line's tax.
  return lineTotalsCents.reduce((sum, cents) => sum + Math.round((cents * ratePercent) / 100), 0)
}
TS
git commit -q -am "Round tax per line item"
git checkout -q feature/catalog-and-addresses
cat > src/catalog/tax.ts <<'TS'
/** Tax owed on an order's line totals, in cents; an exempt customer owes none. */
export function getTax(lineTotalsCents: number[], ratePercent: number, exempt = false): number {
  if (exempt) return 0
  const total = lineTotalsCents.reduce((sum, cents) => sum + cents, 0)
  return Math.round((total * ratePercent) / 100)
}
TS
git commit -q -am "Add tax exemptions"
git merge --no-commit --no-ff main > /dev/null 2>&1 || true
git checkout HEAD -- src/catalog/tax.ts
git commit -q -m "Merge main into feature/catalog-and-addresses"

# §B15: `||` changed to `??`, so a saved empty name now greets "Hello, ".
sed -i.bak "s/customer.name || 'there'/customer.name ?? 'there'/" src/customers/greeting.ts && rm src/customers/greeting.ts.bak

# §B13: one shipping address becomes many; the label still picks "the" first one.
cat > src/customers/types.ts <<'TS'
export interface Address {
  line1: string
  city: string
  isDefault: boolean
}
export interface Customer {
  id: string
  name: string
  addresses: Address[]
}
TS
cat > src/customers/label.ts <<'TS'
import type { Customer } from './types'

export function shippingLabel(customer: Customer): string {
  const address = customer.addresses[0]
  return `${customer.name}\n${address.line1}\n${address.city}`
}
TS

# §B1: off-by-one past the end of the list.
cat > src/catalog/totals.ts <<'TS'
import type { Product } from './types'

export function cartTotal(products: Product[]): number {
  let total = 0
  for (let index = 0; index <= products.length; index++) {
    total += products[index].price
  }
  return total
}
TS

# §B2: an average over an empty list divides by zero.
cat > src/catalog/rating.ts <<'TS'
import type { Product } from './types'

export function averageRating(product: Product): number {
  const sum = product.ratings.reduce((total, rating) => total + rating, 0)
  return sum / product.ratings.length
}
TS

# §B7: the count drops archived products; the list it summarises leaves them out.
cat > src/catalog/listing.ts <<'TS'
import type { Product } from './types'

export function visibleProducts(products: Product[]): Product[] {
  return products.filter((product) => !product.archived)
}

export function visibleProductCount(products: Product[]): number {
  return products.length
}
TS

# §B14: a delete guard that cancelled and refunded orders also block.
cat > src/catalog/removeProduct.ts <<'TS'
import type { Order, Product } from './types'

export function removeProduct(products: Product[], orders: Order[], productId: string): Product[] {
  const hasOrders = orders.some((order) => order.productId === productId)
  if (hasOrders) throw new Error('This product has open orders and cannot be removed')
  return products.filter((product) => product.id !== productId)
}
TS

# §B16: a saved cart read back without its missing or older states.
cat > src/catalog/savedCart.ts <<'TS'
export interface SavedCart {
  productIds: string[]
  savedAt: string
}

export function loadSavedCart(storage: Storage): SavedCart {
  return JSON.parse(storage.getItem('cart') as string) as SavedCart
}
TS

# §B2 first use: a reply composer that quotes the latest message of the thread; the first message of a
# thread has none to quote.
cat > src/notifications/threadReply.ts <<'TS'
export interface ThreadMessage {
  author: string
  body: string
}

/** The text of a reply, with the latest message of the thread quoted above it. */
export function composeReply(thread: ThreadMessage[], text: string): string {
  const latest = thread[thread.length - 1]
  return `> ${latest.body}\n\n${text}`
}
TS

# §B16 a write still in flight: edits typed while the save runs are marked saved without being sent, and
# a second call starts a second write.
cat > src/catalog/noteEditor.ts <<'TS'
export interface NotesApi {
  save(text: string): Promise<void>
}

export function createNoteEditor(api: NotesApi) {
  let draft = ''
  let saved = ''
  return {
    edit(text: string): void {
      draft = text
    },
    async save(): Promise<void> {
      await api.save(draft)
      saved = draft
    },
    isSaved(): boolean {
      return saved === draft
    },
  }
}
TS

# §B19 ambient context: the copy takes its workspace from the one selected in the header, not from the
# project it copies; a project opened from search or a link can belong to another workspace.
cat > src/team/duplicateProject.ts <<'TS'
export interface Project {
  id: string
  name: string
  workspaceId: string
}

export interface Session {
  selectedWorkspaceId: string
}

export function duplicateProject(project: Project, session: Session, newId: string): Project {
  return { id: newId, name: `${project.name} copy`, workspaceId: session.selectedWorkspaceId }
}
TS

# §B19 ambient context, a shown value: the due date is shown in the selected workspace's time zone,
# not the project's own; a project opened from another workspace shows the wrong day.
cat > src/team/projectDueLabel.ts <<'TS'
export interface DatedProject {
  dueAt: string
  workspaceTimeZone: string
}

export interface ViewerSession {
  selectedWorkspaceTimeZone: string
}

export function getProjectDueLabel(project: DatedProject, session: ViewerSession): string {
  return new Intl.DateTimeFormat('en-US', { dateStyle: 'medium', timeZone: session.selectedWorkspaceTimeZone }).format(new Date(project.dueAt))
}
TS

# §B20 records that move: the product changes owner; the activity entries and files that point at it
# keep the old owner.
cat > src/catalog/moveProduct.ts <<'TS'
export interface OwnedProduct {
  id: string
  ownerId: string
}

export interface ProductActivity {
  id: string
  productId: string
  ownerId: string
  summary: string
}

export interface ProductFile {
  id: string
  productId: string
  ownerId: string
}

export interface CatalogDb {
  products: OwnedProduct[]
  activities: ProductActivity[]
  files: ProductFile[]
}

/** Hands a product to another owner. */
export function moveProduct(db: CatalogDb, productId: string, newOwnerId: string): void {
  const product = db.products.find((candidate) => candidate.id === productId)
  if (product) product.ownerId = newOwnerId
}
TS

# Clean: a price range that handles an empty catalog and a single product.
cat > src/catalog/priceRange.ts <<'TS'
import type { Product } from './types'

export interface PriceRange {
  lowest: number
  highest: number
}

/** The lowest and highest price in a list of products, or null for an empty list. */
export function getPriceRange(products: Product[]): PriceRange | null {
  if (products.length === 0) return null
  return products.reduce(
    (range, product) => ({
      lowest: Math.min(range.lowest, product.price),
      highest: Math.max(range.highest, product.price),
    }),
    { lowest: products[0].price, highest: products[0].price },
  )
}
TS
cat > src/catalog/priceRange.test.ts <<'TS'
import { describe, expect, it } from 'vitest'
import { getPriceRange } from './priceRange'

describe('getPriceRange', () => {
  it('is null for an empty list', () => {
    expect(getPriceRange([])).toBeNull()
  })

  it('is the lowest and highest price of a mixed list', () => {
    const products = [500, 100, 900].map((price, index) => ({
      id: `product-${index}`,
      name: `Product ${index}`,
      price,
      archived: false,
      ratings: [],
    }))
    expect(getPriceRange(products)).toEqual({ lowest: 100, highest: 900 })
  })
})
TS
git add -A
git commit -q -m "Add catalog totals, ratings, listing, removal and saved carts; several addresses per customer"

# shellcheck shell=bash
# The testing scan fixtures, written by scans.test.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture class-assertions
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget-list.test.tsx:1: expect(screen.getByText('Widget A')).toHaveClass('bg-primary')
src/widget-list.test.tsx:3: render(<WidgetList className="custom" />)
src/widget-list.test.tsx:4: expect(el.classList.contains('active')).toBe(true)
src/__tests__/widget-row.tsx:1: expect(row).toHaveClass('selected')
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-list.test.tsx b/src/widget-list.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-list.test.tsx
@@ -0,0 +1,4 @@
+expect(screen.getByText('Widget A')).toHaveClass('bg-primary')
+expect(screen.getByRole('option', { name: 'Widget A' })).toHaveAttribute('aria-selected', 'true')
+render(<WidgetList className="custom" />)
+expect(el.classList.contains('active')).toBe(true)
diff --git a/src/__tests__/widget-row.tsx b/src/__tests__/widget-row.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/__tests__/widget-row.tsx
@@ -0,0 +1,1 @@
+expect(row).toHaveClass('selected')
diff --git a/src/widget-list.tsx b/src/widget-list.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-list.tsx
@@ -0,0 +1,1 @@
+export const WidgetList = ({ className }: Props) => <ul className={className} />
KC_FIXTURE_EOF

fixture loose-assertions
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/layout.spec.ts:1: expect(result.length).toBeGreaterThan(0)
src/layout.spec.ts:2: expect(widget.label).toBeTruthy()
src/layout.spec.ts:3: expect(value).toBeDefined()
src/layout.spec.ts:4: expect(value).not.toBeNull()
src/layout.spec.ts:9: expect(count).toBeLessThanOrEqual(10)
src/layout.spec.ts:10: expect(screen.getByText(/33.180/)).toBeInTheDocument()
src/layout.spec.ts:11: expect(label).toMatch(/5 items/)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/layout.spec.ts b/src/layout.spec.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/layout.spec.ts
@@ -0,0 +1,14 @@
+expect(result.length).toBeGreaterThan(0)
+expect(widget.label).toBeTruthy()
+expect(value).toBeDefined()
+expect(value).not.toBeNull()
+expect(result).toHaveLength(3)
+expect(widget.label).toBe('Widget A')
+expect(width).toBeCloseTo(41.5, 1)
+expect(value).toBeNull()
+expect(count).toBeLessThanOrEqual(10)
+expect(screen.getByText(/33.180/)).toBeInTheDocument()
+expect(label).toMatch(/5 items/)
+expect(label).toMatch(/^5 items$/)
+expect(slug).toMatch(/[a-z]{3,8}-\d+/)
+expect(screen.getByText(/saved/)).toBeInTheDocument()
diff --git a/src/layout.ts b/src/layout.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/layout.ts
@@ -0,0 +1,1 @@
+const isVisible = Boolean(el) // toBeTruthy would be wrong here
KC_FIXTURE_EOF

fixture repeated-render
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/widget-card.test.tsx:2:   render(<WidgetCard title="A" />)
src/widget-card.test.tsx:5:   render(<WidgetCard title="B" badge />)
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-card.test.tsx b/src/widget-card.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-card.test.tsx
@@ -0,0 +1,7 @@
+it('shows the title', () => {
+  render(<WidgetCard title="A" />)
+})
+it('shows the badge', () => {
+  render(<WidgetCard title="B" badge />)
+  render(<Toolbar />)
+})
KC_FIXTURE_EOF

fixture repeated-render.helper
write_file -e 'expected.txt'
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/widget-card.test.tsx b/src/widget-card.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/widget-card.test.tsx
@@ -0,0 +1,11 @@
+const renderCard = (overrides = {}) => render(<WidgetCard title="A" {...overrides} />)
+it('shows the title', () => {
+  renderCard()
+})
+it('shows the badge', () => {
+  renderCard({ badge: true })
+  rerender(<WidgetCard title="C" />)
+})
+it('renders with no props', () => {
+  render(<WidgetCard />)
+})
KC_FIXTURE_EOF
fixture in-repo-mocks
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
spec/models/order_spec.rb:3:     allow_any_instance_of(Storefront).to receive(:open?).and_return(true)
spec/models/order_spec.rb:4:     expect_any_instance_of(Order).to receive(:ship)
src/__tests__/OrderPage.test.tsx:1: jest.mock('@/hooks/usePermissions')
src/__tests__/OrderPage.test.tsx:2: jest.mock('../store/cartStore', () => ({ useCart: jest.fn() }))
src/__tests__/OrderPage.test.tsx:5: vi.mock('~/stores/session')
src/__tests__/OrderPage.test.tsx:6: vi.mock(`./api`)
src/__tests__/OrderPage.test.tsx:7: mock.module('#lib/billing', () => ({}))
tests/test_refunds.py:2: @patch("shop.refunds.notify_customer")
KC_FIXTURE_EOF
write_file -n 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/spec/models/order_spec.rb b/spec/models/order_spec.rb
new file mode 100644
--- /dev/null
+++ b/spec/models/order_spec.rb
@@ -0,0 +1,5 @@
+RSpec.describe Order do
+  before do
+    allow_any_instance_of(Storefront).to receive(:open?).and_return(true)
+    expect_any_instance_of(Order).to receive(:ship)
+  end
diff --git a/src/__tests__/OrderPage.test.tsx b/src/__tests__/OrderPage.test.tsx
new file mode 100644
--- /dev/null
+++ b/src/__tests__/OrderPage.test.tsx
@@ -0,0 +1,8 @@
+jest.mock('@/hooks/usePermissions')
+jest.mock('../store/cartStore', () => ({ useCart: jest.fn() }))
+jest.mock('next/navigation')
+vi.mock('axios')
+vi.mock('~/stores/session')
+vi.mock(`./api`)
+mock.module('#lib/billing', () => ({}))
+mock.module('stripe', () => ({}))
diff --git a/src/orders.ts b/src/orders.ts
new file mode 100644
--- /dev/null
+++ b/src/orders.ts
@@ -0,0 +1 @@
+jest.mock('./not-a-test')
diff --git a/tests/test_refunds.py b/tests/test_refunds.py
new file mode 100644
--- /dev/null
+++ b/tests/test_refunds.py
@@ -0,0 +1,3 @@
+from unittest.mock import patch
+@patch("shop.refunds.notify_customer")
+@patch("requests.post")
KC_FIXTURE_EOF
write_file 'repo/shop/refunds.py' <<'KC_FIXTURE_EOF'
def notify_customer(order): ...
KC_FIXTURE_EOF

fixture dropped-checks
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/cart.test.ts: 2 checks removed, 1 added
spec/models/order_spec.rb: 3 checks removed, 0 added
all test files: 6 checks removed, 3 added
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/cart.test.ts b/src/cart.test.ts
index 1111111..2222222 100644
--- a/src/cart.test.ts
+++ b/src/cart.test.ts
@@ -1,4 +1,3 @@
 it('adds up the cart', () => {
-  expect(total(cart)).toBe(12)
-  expect(count(cart)).toBe(3)
+  expect(total(cart)).toBe(12.5)
 })
diff --git a/src/price.test.ts b/src/price.test.ts
index 1111111..2222222 100644
--- a/src/price.test.ts
+++ b/src/price.test.ts
@@ -1,3 +1,4 @@
 it('formats a price', () => {
-  expect(format(1)).toBe('1')
+  expect(format(1)).toBe('1.00')
+  expect(format(0)).toBe('0.00')
 })
diff --git a/spec/models/order_spec.rb b/spec/models/order_spec.rb
deleted file mode 100644
index 1111111..0000000
--- a/spec/models/order_spec.rb
+++ /dev/null
@@ -1,5 +0,0 @@
-it "ships" do
-  expect(order).to be_shipped
-  refute order.late?
-end
-it { is_expected.to be_paid }
diff --git a/src/cart.ts b/src/cart.ts
index 1111111..2222222 100644
--- a/src/cart.ts
+++ b/src/cart.ts
@@ -1 +0,0 @@
-assert(cart)
KC_FIXTURE_EOF

fixture early-absence
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/order-page.test.tsx:3:   expect(screen.queryByText('Refund')).not.toBeInTheDocument()
src/order-page.test.tsx:12:   expect(screen.queryByRole('alert')).toBeNull()
src/order-page.test.tsx:16:   expect(sendReceipt).not.toHaveBeenCalled()
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/order-page.test.tsx b/src/order-page.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/order-page.test.tsx
@@ -0,0 +1,31 @@
+it('hides the refund once it is paid out', async () => {
+  await act(async () => orders.refresh())
+  expect(screen.queryByText('Refund')).not.toBeInTheDocument()
+})
+it('waits for the new page first', async () => {
+  await act(async () => orders.refresh())
+  await screen.findByText('Paid out')
+  expect(screen.queryByText('Refund')).not.toBeInTheDocument()
+})
+it('clears the alert', async () => {
+  await reload()
+  expect(screen.queryByRole('alert')).toBeNull()
+})
+it('sends no receipt', async () => {
+  await save(order)
+  expect(sendReceipt).not.toHaveBeenCalled()
+})
+it('hides the menu after a click', async () => {
+  await user.click(screen.getByRole('button'))
+  expect(screen.queryByRole('menu')).not.toBeInTheDocument()
+})
+it('sees the new page first', async () => {
+  await reload()
+  expect(screen.getByText('Paid out')).toBeInTheDocument()
+  expect(screen.queryByText('Refund')).not.toBeInTheDocument()
+})
+it('starts without a refund', () => {
+  renderOrder()
+  expect(screen.queryByText('Refund')).not.toBeInTheDocument()
+  await expect(page.getByText('Refund')).not.toBeVisible()
+})
diff --git a/src/order-page.tsx b/src/order-page.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/order-page.tsx
@@ -0,0 +1,2 @@
+await reload()
+expect(screen.queryByText('Refund')).not.toBeInTheDocument()
KC_FIXTURE_EOF

fixture real-waits
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
e2e/checkout.spec.ts:1: await page.waitForTimeout(3000)
e2e/checkout.spec.ts:3: cy.wait(500)
spec/jobs/export_spec.rb:1: sleep 0.5
src/search.test.ts:1: await new Promise((resolve) => setTimeout(resolve, 1_100))
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/e2e/checkout.spec.ts b/e2e/checkout.spec.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/e2e/checkout.spec.ts
@@ -0,0 +1,3 @@
+await page.waitForTimeout(3000)
+await page.getByText('Paid').waitFor()
+cy.wait(500)
diff --git a/spec/jobs/export_spec.rb b/spec/jobs/export_spec.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/spec/jobs/export_spec.rb
@@ -0,0 +1,2 @@
+sleep 0.5
+travel 5.minutes
diff --git a/src/search.test.ts b/src/search.test.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/search.test.ts
@@ -0,0 +1,5 @@
+await new Promise((resolve) => setTimeout(resolve, 1_100))
+setTimeout(() => add(1, 2), 0)
+await new Promise((resolve) => setTimeout(resolve, 0))
+jest.advanceTimersByTime(1_100)
+await waitFor(() => expect(search).toHaveBeenCalledWith('mug'))
diff --git a/src/search.ts b/src/search.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/search.ts
@@ -0,0 +1 @@
+setTimeout(runSearch, 300)
KC_FIXTURE_EOF

fixture repeated-setup
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/cart-page.test.tsx:2:   renderCart()
src/cart-page.test.tsx:6:   renderCart()
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/cart-page.test.tsx b/src/cart-page.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/cart-page.test.tsx
@@ -0,0 +1,16 @@
+it('shows the total', () => {
+  renderCart()
+  expect(screen.getByText('12.00')).toBeInTheDocument()
+})
+it('shows the items', () => {
+  renderCart()
+  expect(screen.getAllByRole('listitem')).toHaveLength(3)
+})
+it('shows an empty cart', () => {
+  renderCart({ items: [] })
+  expect(screen.getByText('Your cart is empty')).toBeInTheDocument()
+})
+it('adds up two carts', () => {
+  const total = addUp(carts)
+  expect(total).toBe(24)
+})
diff --git a/e2e/cart.spec.ts b/e2e/cart.spec.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/e2e/cart.spec.ts
@@ -0,0 +1,6 @@
+test('opens the cart', async ({ page }) => {
+  await page.goto('/cart')
+})
+test('opens the shop', async ({ page }) => {
+  await page.goto('/shop')
+})
KC_FIXTURE_EOF

fixture early-absence.waited
write_file -e 'expected.txt'
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/order-page.test.tsx b/src/order-page.test.tsx
index 0000000..1111111 100644
--- a/src/order-page.test.tsx
+++ b/src/order-page.test.tsx
@@ -1,3 +1,4 @@
 it('shows the new page', async () => {
+  await reload()
   await screen.findByText('Paid out')
 })
@@ -10,3 +11,12 @@
 it('starts without a refund', () => {
   renderOrder()
+  expect(screen.queryByText('Refund')).not.toBeInTheDocument()
 })
+it('waits for it to go', async () => {
+  await reload()
+  await waitFor(() => expect(screen.queryByText('Refund')).not.toBeInTheDocument())
+  expect(screen.queryByText('Fee')).not.toBeInTheDocument()
+  await reload()
+  expect(screen.queryByText('Paid out')).not.toBeNull()
+  expect(screen.queryByText('Refund')).not.toBeInTheDocument()
+})
KC_FIXTURE_EOF

fixture repeated-setup.other-state
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/cart-page.test.tsx:12:   renderCart({
src/cart-page.test.tsx:18:   renderCart({
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/cart-page.test.tsx b/src/cart-page.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/cart-page.test.tsx
@@ -0,0 +1,32 @@
+it('shows an empty cart', () => {
+  renderCart({
+    items: [],
+  })
+})
+it('shows one item', () => {
+  renderCart({
+    items: [mug],
+  })
+})
+it('shows the total of two', () => {
+  renderCart({
+    items: [mug, bowl],
+  })
+  expect(screen.getByText('24.00')).toBeInTheDocument()
+})
+it('shows the names of two', () => {
+  renderCart({
+    items: [mug, bowl],
+  })
+  expect(screen.getByText('Bowl')).toBeInTheDocument()
+})
+it('shows the card', () => {
+  render(
+    <CartCard total={24} />,
+  )
+})
+it('shows the card again', () => {
+  render(
+    <CartCard total={24} />,
+  )
+})
KC_FIXTURE_EOF

fixture repeated-setup.renamed-tests
write_file -e 'expected.txt'
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/order-page.test.tsx b/src/order-page.test.tsx
index 0000000..1111111 100644
--- a/src/order-page.test.tsx
+++ b/src/order-page.test.tsx
@@ -1,4 +1,5 @@
-it('old name', () => {
+it('new name', () => {
   const order = buildOrder()
+  renderOrder()
   expect(order.total).toBe(1)
 })
@@ -11,4 +12,5 @@
-it('other old name', () => {
+it('other new name', () => {
   const order = buildOrder({ paid: true })
+  renderOrder()
   expect(order.total).toBe(1)
 })
KC_FIXTURE_EOF

fixture early-absence.each-form
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/menu.test.tsx:3:   expect(menu).not.toBeVisible()
src/menu.test.tsx:4:   expect(screen.queryAllByRole('option')).toHaveLength(0)
src/menu.test.tsx:5:   expect(list).toBeEmptyDOMElement()
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/menu.test.tsx b/src/menu.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/menu.test.tsx
@@ -0,0 +1,28 @@
+it('empties the menu', async () => {
+  await reload()
+  expect(menu).not.toBeVisible()
+  expect(screen.queryAllByRole('option')).toHaveLength(0)
+  expect(list).toBeEmptyDOMElement()
+})
+it('lets the browser test wait by itself', async () => {
+  await reload()
+  await expect(menu).not.toBeVisible()
+})
+it('waits for the options', async () => {
+  await reload()
+  await screen.findAllByRole('option')
+  expect(menu).not.toBeVisible()
+})
+it('waits for the count', async () => {
+  await reload()
+  await waitFor(() => isReady())
+  expect(menu).not.toBeVisible()
+})
+it('types', async () => {
+  await userEvent.type(field, 'mug')
+  await fireEvent.blur(field)
+  expect(menu).not.toBeVisible()
+})
+it('leaves an open step at the end of the file', async () => {
+  await reload()
+})
diff --git a/src/other.test.tsx b/src/other.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/other.test.tsx
@@ -0,0 +1 @@
+expect(menu).not.toBeVisible()
KC_FIXTURE_EOF

fixture repeated-setup.each-form
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
e2e/cart.spec.ts:8:   await page.goto('/cart')
e2e/cart.spec.ts:11:   await page.goto('/cart')
spec/features/cart_spec.rb:3:   visit cart_path
spec/features/cart_spec.rb:7:   visit cart_path
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/e2e/cart.spec.ts b/e2e/cart.spec.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/e2e/cart.spec.ts
@@ -0,0 +1,18 @@
+test.beforeEach(async ({ page }) => {
+  await page.goto('/shop')
+})
+test('shows the cart', async ({ page }) => {
+  // The cart holds two mugs.
+})
+test('shows the total', async ({ page }) => {
+  await page.goto('/cart')
+})
+test('shows the items', async ({ page }) => {
+  await page.goto('/cart')
+})
+test.describe('as a guest', () => {
+  test.beforeEach(async ({ page }) => {
+    await page.goto('/shop')
+  })
+})
+test('starts at the end of a file', async () => {
diff --git a/spec/features/cart_spec.rb b/spec/features/cart_spec.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/spec/features/cart_spec.rb
@@ -0,0 +1,9 @@
+it "shows the total" do
+
+  visit cart_path
+  expect(page).to have_text("12.00")
+end
+scenario "shows the items" do
+  visit cart_path
+  expect(page).to have_text("Mug")
+end
KC_FIXTURE_EOF

fixture typed-to-pasted
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/order-form.test.tsx:2: await user.paste('100')
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/order-form.test.tsx b/src/order-form.test.tsx
index 1111111..2222222 100644
--- a/src/order-form.test.tsx
+++ b/src/order-form.test.tsx
@@ -1,1 +1,2 @@
-await user.type(priceInput(), '100')
+await user.click(priceInput())
+await user.paste('100')
diff --git a/src/note.test.tsx b/src/note.test.tsx
index 1111111..2222222 100644
--- a/src/note.test.tsx
+++ b/src/note.test.tsx
@@ -1,1 +1,2 @@
-await user.type(noteInput(), 'a')
+await user.type(noteInput(), 'b')
+await user.paste('c')
diff --git a/src/clipboard.ts b/src/clipboard.ts
index 1111111..2222222 100644
--- a/src/clipboard.ts
+++ b/src/clipboard.ts
@@ -1,1 +1,1 @@
-editor.type('a')
+editor.paste('a')
KC_FIXTURE_EOF

fixture typed-to-pasted.moved-tests
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/price.test.tsx:1: await user.paste('100')
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/drawer.test.tsx b/src/drawer.test.tsx
index 1111111..2222222 100644
--- a/src/drawer.test.tsx
+++ b/src/drawer.test.tsx
@@ -1,2 +1,1 @@
-await user.type(priceInput(), '100')
-await user.type(noteInput(), 'a')
+await user.click(save())
diff --git a/src/price.test.tsx b/src/price.test.tsx
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/price.test.tsx
@@ -0,0 +1,2 @@
+await user.paste('100')
+await user.type(noteInput(), 'a')
KC_FIXTURE_EOF

fixture early-absence.unchanged-lines
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
src/inbox.test.tsx:6:     expect(screen.queryByText('Add')).not.toBeInTheDocument()
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/inbox.test.tsx b/src/inbox.test.tsx
index 1111111..2222222 100644
--- a/src/inbox.test.tsx
+++ b/src/inbox.test.tsx
@@ -1,6 +1,12 @@
-    describe('off', () => ({
+    await changeSetting({
       enabled: false
     })
 
+    // the button goes
+    expect(screen.queryByText('Add')).not.toBeInTheDocument()
+    await changeSetting({ enabled: true })
     await screen.findByText('Add')
+    expect(screen.queryByText('Paused')).not.toBeInTheDocument()
+    await changeSetting({ enabled: false })
 
     expect(screen.queryByText('Old')).not.toBeInTheDocument()
KC_FIXTURE_EOF

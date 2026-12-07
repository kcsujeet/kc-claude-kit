# shellcheck shell=bash
# The testing sweep fixtures, written by run-sweeps.sh into a scratch folder: each `fixture` is a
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
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/layout.spec.ts b/src/layout.spec.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/layout.spec.ts
@@ -0,0 +1,9 @@
+expect(result.length).toBeGreaterThan(0)
+expect(widget.label).toBeTruthy()
+expect(value).toBeDefined()
+expect(value).not.toBeNull()
+expect(result).toHaveLength(3)
+expect(widget.label).toBe('Widget A')
+expect(width).toBeCloseTo(41.5, 1)
+expect(value).toBeNull()
+expect(count).toBeLessThanOrEqual(10)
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

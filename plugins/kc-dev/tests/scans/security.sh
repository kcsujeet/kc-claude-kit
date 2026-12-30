# shellcheck shell=bash
# The security scan fixtures, written by scans.test.sh into a scratch folder: each `fixture` is a
# folder holding input.diff, expected.txt and an optional repo/ (untracked.txt lists repo files left
# untracked); each `write_file` writes one file of it from the heredoc (-n: no newline at its end; -e: empty).

fixture request-surface
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
app/controllers/payments_controller.rb:1: class PaymentsController < ApplicationController
app/controllers/payments_controller.rb:2:   skip_before_action :authenticate_user!, only: :return
app/controllers/payments_controller.rb:4:   def return
app/controllers/payments_controller.rb:5:     payment = Payment.find(params[:payment_id])
app/controllers/payments_controller.rb:6:     order = Order.find(params[:order_id])
app/controllers/payments_controller.rb:8:     redirect_to params[:return_to]
app/controllers/payments_controller.rb:13:   def order_params
app/controllers/payments_controller.rb:14:     params.require(:order).permit(:note)
config/routes.rb:12:   get "/payments/return", to: "payments#return"
config/routes.rb:13:   resources :invoices, only: [:show]
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/app/controllers/payments_controller.rb b/app/controllers/payments_controller.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/app/controllers/payments_controller.rb
@@ -0,0 +1,16 @@
+class PaymentsController < ApplicationController
+  skip_before_action :authenticate_user!, only: :return
+
+  def return
+    payment = Payment.find(params[:payment_id])
+    order = Order.find(params[:order_id])
+    order.update!(paid_at: Time.current, payment_id: payment.id)
+    redirect_to params[:return_to]
+  end
+
+  private
+
+  def order_params
+    params.require(:order).permit(:note)
+  end
+end
diff --git a/config/routes.rb b/config/routes.rb
index 1111111..2222222 100644
--- a/config/routes.rb
+++ b/config/routes.rb
@@ -10,3 +10,6 @@
 Rails.application.routes.draw do
   root "orders#index"
+  get "/payments/return", to: "payments#return"
+  resources :invoices, only: [:show]
+  # the invoice page is public
 end
diff --git a/app/models/order.rb b/app/models/order.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/app/models/order.rb
@@ -0,0 +1,3 @@
+class Order < ApplicationRecord
+  def paid? = paid_at.present?
+end
diff --git a/spec/requests/payments_spec.rb b/spec/requests/payments_spec.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/spec/requests/payments_spec.rb
@@ -0,0 +1,2 @@
+  get "/payments/return", params: { payment_id: payment.id }
+  expect(session[:order_id]).to be_nil
KC_FIXTURE_EOF

fixture request-surface.next-express
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
app/api/orders/[id]/route.ts:1: import { NextRequest, NextResponse } from "next/server"
app/api/orders/[id]/route.ts:3: export async function GET(request: NextRequest, { params }: { params: { id: string } }) {
app/api/orders/[id]/route.ts:4:   const token = request.headers.get("authorization")
app/api/orders/[id]/route.ts:5:   const returnTo = new URL(request.url).searchParams.get("return_to")
app/api/orders/[id]/route.ts:6:   const order = await db.order.findUnique({ where: { id: params.id } })
app/api/orders/[id]/route.ts:10: export const POST = async (request: NextRequest) => {
app/api/orders/[id]/route.ts:11:   const body = await request.json()
src/server/orders-router.js:2: router.get("/orders/:id", requireAuth, async (req, res) => {
src/server/orders-router.js:3:   const order = await Order.findById(req.params.id)
src/server/orders-router.js:6: router.post("/orders/:id/pay", async (req, res) => {
src/server/orders-router.js:7:   const session = req.cookies.checkout
src/server/orders-router.js:8:   await charge(order, req.body.amount)
src/server/orders-router.js:10: app.use(express.json())
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/app/api/orders/[id]/route.ts b/app/api/orders/[id]/route.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/app/api/orders/[id]/route.ts
@@ -0,0 +1,13 @@
+import { NextRequest, NextResponse } from "next/server"
+
+export async function GET(request: NextRequest, { params }: { params: { id: string } }) {
+  const token = request.headers.get("authorization")
+  const returnTo = new URL(request.url).searchParams.get("return_to")
+  const order = await db.order.findUnique({ where: { id: params.id } })
+  return NextResponse.json(order)
+}
+
+export const POST = async (request: NextRequest) => {
+  const body = await request.json()
+  return NextResponse.json(await db.order.create({ data: { total: body.total } }))
+}
diff --git a/src/server/orders-router.js b/src/server/orders-router.js
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/server/orders-router.js
@@ -0,0 +1,11 @@
+const router = express.Router()
+router.get("/orders/:id", requireAuth, async (req, res) => {
+  const order = await Order.findById(req.params.id)
+  res.json(order)
+})
+router.post("/orders/:id/pay", async (req, res) => {
+  const session = req.cookies.checkout
+  await charge(order, req.body.amount)
+})
+app.use(express.json())
+module.exports = router
diff --git a/src/server/orders-router.test.js b/src/server/orders-router.test.js
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/server/orders-router.test.js
@@ -0,0 +1,2 @@
+  const res = await request(app).get("/orders/1").set("cookie", cookies)
+  expect(req.params.id).toBe("1")
KC_FIXTURE_EOF

fixture request-surface.no-hits
write_file -e 'expected.txt'
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/src/orders/total.ts b/src/orders/total.ts
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/src/orders/total.ts
@@ -0,0 +1,3 @@
+export const total = (items: Item[]) => items.reduce((sum, item) => sum + item.price, 0)
+const sessionLength = 30
+const paramsCount = 2
diff --git a/app/models/order.rb b/app/models/order.rb
index 1111111..2222222 100644
--- a/app/models/order.rb
+++ b/app/models/order.rb
@@ -3,2 +3,3 @@
 class Order < ApplicationRecord
+  def total = items.sum(&:price)
 end
diff --git a/README.md b/README.md
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/README.md
@@ -0,0 +1,1 @@
+Call `params[:id]` to read the route id.
KC_FIXTURE_EOF

fixture retry-any-error
write_file 'expected.txt' <<'KC_FIXTURE_EOF'
app/jobs/export_orders_job.rb:2:   retry_on StandardError, wait: 5.seconds
app/jobs/export_orders_job.rb:3:   retry_on Timeout::Error, StandardError
tasks/orders.py:1: @app.task(autoretry_for=(Exception,), max_retries=5)
tasks/orders.py:2: @retry(retry=retry_if_exception_type(Exception))
KC_FIXTURE_EOF
write_file 'input.diff' <<'KC_FIXTURE_EOF'
diff --git a/app/jobs/export_orders_job.rb b/app/jobs/export_orders_job.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/app/jobs/export_orders_job.rb
@@ -0,0 +1,7 @@
+class ExportOrdersJob < ApplicationJob
+  retry_on StandardError, wait: 5.seconds
+  retry_on Timeout::Error, StandardError
+  retry_on Timeout::Error, wait: 5.seconds
+  # retry_on StandardError would send the email twice
+  discard_on StandardError
+end
diff --git a/spec/jobs/export_orders_job_spec.rb b/spec/jobs/export_orders_job_spec.rb
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/spec/jobs/export_orders_job_spec.rb
@@ -0,0 +1 @@
+  retry_on StandardError
diff --git a/tasks/orders.py b/tasks/orders.py
new file mode 100644
index 0000000..1111111
--- /dev/null
+++ b/tasks/orders.py
@@ -0,0 +1,4 @@
+@app.task(autoretry_for=(Exception,), max_retries=5)
+@retry(retry=retry_if_exception_type(Exception))
+@app.task(autoretry_for=(TimeoutError,), max_retries=5)
+@app.task(autoretry_for=(requests.RequestException,))
KC_FIXTURE_EOF

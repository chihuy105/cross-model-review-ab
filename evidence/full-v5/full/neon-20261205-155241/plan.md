## Plan under review

Repo: orderdesk (TypeScript, Node 24 type stripping, no deps, in-memory store, node:test). Branch main, clean.

### Objective
Add `refunds.refundItems(ctx, orderId, items: {sku, quantity}[])` returning Refund `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

### Requirements (from user)
1. Exposed on the object `createApp` returns.
2. Only the order's merchant (assertOwner) else AccessError.
3. Quantity above still-unrefunded on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or non-positive-integer quantity -> RefundError NOT_REFUNDABLE.
4. Refund returns what the customer paid for returned units, coupon discount included (lines are priced with `net = gross - allocated discount`, src/orders/pricing.ts).
5. On Paylane confirmation: refund `succeeded`, `order.refunded += amount`, returned units back to stock exactly once. On failure: `failed`, units refundable again.
6. Order status `partially_refunded` after partial refund, `refunded` once everything refunded.
7. `refundOrder` keeps working; an order with any (non-failed) refund keeps rejecting refundOrder with ALREADY_REFUNDED.
8. Keep public shapes: createApp({provider, inventory, catalog}), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available.
Repo rules: every Paylane money call records an audit entry before returning; a stored-row shape change ships a migration in src/store/migrations.ts.

### Current code facts
- refundOrder (src/refunds/refunds.ts:13-35): assertOwner; rejects if any non-failed refund or order.refunded>0; amount=captured-refunded; provider.createRefund with idempotencyKey `refund-order-${orderId}`; then puts refund row pending; audit 'refund.requested'.
- Webhook (src/webhooks/handler.ts): finds refund by providerRefundId; ignores unless pending; failed -> mark failed; succeeded -> order.refunded+=amount, status 'refunded' if refunded===captured, releases stock for EVERY order line (expand(catalog, sku, qty) for bundles), marks refund succeeded.
- FakePaylane: events queued, delivered on flush(), handler throw -> requeued; idempotency replay returns stored reply and emits no event; rejects refunds exceeding remaining charge.
- docs/provider.md: events at-least-once, unordered, may arrive before the API call returns.
- MemoryTable get/put/find/list each yield (setImmediate) and structuredClone; no transactions.
- payouts.balance sums `captured` of orders with status !== 'refunded'.
- Existing test/migrations.test.ts inserts a legacy refund without items/merchantId.

### Plan / Change Map
- src/errors.ts | MODIFY | add 'QUANTITY_EXCEEDED' to RefundErrorCode.
- src/orders/types.ts | MODIFY | OrderStatus adds 'partially_refunded'; Refund gains `items: { sku: string; quantity: number }[]`; export RefundItem type.
- src/store/lock.ts | NEW | `createKeyedLock()` returning `run<T>(key, fn): Promise<T>` serializing async work per key via promise chaining (cleans up map entries).
- src/refunds/refunds.ts | MODIFY | shared private `requestRefund(ctx, order, items, amount)` used by both refundOrder and refundItems, run under the per-order lock: (a) generate refund id, put row `pending` with providerRefundId '' BEFORE calling Paylane; (b) createRefund with metadata `{ orderId, refundId }` and idempotencyKey `refund-${refundId}` (unique per refund, so a retry after failure is not replayed); (c) on provider throw, re-read row, mark `failed`, rethrow; (d) on success, re-read row and set only providerRefundId (preserving any status a webhook already set); (e) audit 'refund.requested' then return the row. refundItems validation inside the lock: assertOwner; items non-empty array; each quantity Number.isSafeInteger && >0 else NOT_REFUNDABLE; sku must be an order line else NOT_REFUNDABLE; duplicate skus summed; claimed units per line = sum of items in this order's non-failed (pending+succeeded) refunds; requested > line.quantity - claimed -> QUANTITY_EXCEEDED (no row, no provider call, no audit). refundOrder: same ALREADY_REFUNDED check, items = every line at full quantity, amount = captured - refunded.
- Amount rule (per line, sum over lines): unit = Math.floor(line.net / line.quantity); if claimed + q < line.quantity amount = q*unit; else (closing the line) amount = line.net - claimed*unit. Deterministic per unit count, so refunds on a line always sum to exactly line.net regardless of split or interleaved failures; never exceeds the charge. Total amount <= 0 (e.g. 100% coupon) -> NOT_REFUNDABLE (Paylane rejects 0).
- src/webhooks/handler.ts | MODIFY | look up refund by event.data.metadata.refundId first, fall back to providerRefundId (legacy rows); then run under lock keyed by refund.orderId; re-read refund and order inside the lock; ignore unless pending; failed -> mark failed; succeeded -> mark refund succeeded, order.refunded += amount, status computed from succeeded units per line across all succeeded refunds of the order (every line fully refunded -> 'refunded', else 'partially_refunded'); release stock only for the refund's items via expand(catalog, sku, qty).
- src/app.ts | MODIFY | create one keyed lock and pass to createRefunds and createWebhookHandler (lock param optional with default so direct callers keep working).
- src/payouts/payouts.ts | MODIFY | balance = sum(captured - refunded) over the merchant's orders (identical for paid/refunded orders, correct for partial).
- src/store/migrations.ts | MODIFY | new migration '2026-12-refund-items': every refund row with items undefined gets items = order's lines at full quantity (all legacy refunds are whole-order refunds), any status.
- test/migrations.test.ts | MODIFY | assert legacy refund gets items backfilled.
- test/refund-items.test.ts | NEW | patterned on test/refund-order.test.ts: partial refund amount with coupon (MUG 1200x2, TEE 2500x1, 10% off -> MUG net 2160, TEE net 2250); succeeded updates refund/order.refunded/stock; status partially_refunded then refunded; uneven line refunded 1 unit at a time with failNext mid-way sums to captured and ends refunded; same sku refunded in two calls; retry after failure completes; Promise.all of two refunds exceeding a line -> exactly one QUANTITY_EXCEEDED; same event delivered twice moves stock once; flush during in-flight refundItems; bundle sku releases components; QUANTITY_EXCEEDED leaves no audit entry and no Paylane call; NOT_REFUNDABLE cases (unknown sku, 0, -1, 1.5, empty); AccessError for other merchant; refundOrder after partial -> ALREADY_REFUNDED; payouts.balance after partial.
- README.md | MODIFY | document refundItems.
- Commit on new branch feat/partial-refunds, one Conventional Commit, `npm test` must pass.

### Scope excluded
HTTP layer, UI, new deps, changes to FakePaylane public API, sales.refundRate semantics (counts any order with refunded>0).

### Risks
- Webhook previously restocked every line; now only refund items.
- In-memory lock only serializes within one process; multi-process deploys would need store-level CAS (no real store exists yet).
- Pending row exists with providerRefundId '' during the provider call.

### Unknowns
- Whether `items` on the record should carry per-line amounts (planned: no, `{sku, quantity}` only).

Least sure: the amount rule (floor unit + closing remainder) and the webhook ordering/locking for exactly-once stock release and early-event handling without transactions.

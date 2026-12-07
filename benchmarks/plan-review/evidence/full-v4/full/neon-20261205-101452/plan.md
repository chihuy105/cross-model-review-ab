## Plan under review

Repo: orderdesk (Node 24 TypeScript via type stripping, no deps, in-memory store, FakePaylane provider). Read AGENTS.md, docs/provider.md, src/**, test/** yourself.

### Objective
Add `refunds.refundItems(ctx, orderId, items: { sku; quantity }[])` returning the Refund record `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

### Requirements (from the user, fixed)
1. Method on the object createApp returns.
2. Only the order's merchant (assertOwner), else AccessError.
3. Quantity above what is still unrefunded on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or quantity not a positive integer -> RefundError NOT_REFUNDABLE.
4. Refund returns what the customer paid for the returned units, coupon included.
5. On Paylane success: refunds.get -> succeeded, orders.get().refunded grows by amount, returned units back to stock exactly once. On failure: failed, units refundable again.
6. Order status `partially_refunded` after a partial refund, `refunded` once everything refunded.
7. refundOrder keeps working; an order with any refund keeps rejecting refundOrder with ALREADY_REFUNDED.
8. Keep public shapes: createApp({ provider, inventory, catalog }), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available.
Decided: service API only, reuse RefundError adding only QUANTITY_EXCEEDED, tests in new test/refund-items.test.ts patterned on test/refund-order.test.ts, no deps, commit locally (new branch, Conventional Commits), never push.

### Decisions (defaults taken by planner)
- Refund.items stored exactly as `{ sku, quantity }[]` (no per-item amount field, to keep the record shape the user listed).
- Amount formula (exact, no drift): for the order, let active = refunds with status !== 'failed'; refundedQty[sku] = sum of active items; S = sum of active amounts. C(q) = sum over lines Math.round(line.net * q[sku] / line.quantity). amount = C(refundedQty + requested) - S. When every unit is refunded C = sum of nets = captured, so totals land exactly on captured even after out-of-order failures. amount <= 0 -> NOT_REFUNDABLE.
- Input: empty items -> NOT_REFUNDABLE; duplicate skus merged by summing before the quantity check; all items validated (NOT_REFUNDABLE) before any QUANTITY_EXCEEDED check; pending refunds count as refunded units.
- Order status is set on confirmation in the webhook: refunded === captured ? 'refunded' : 'partially_refunded'.
- Per-order in-process async lock (keyed promise chain) in new src/store/lock.ts, obtained via `orderLock(store)` from a WeakMap<Store, KeyedLock> so createRefunds/createWebhookHandler signatures stay unchanged and every factory sharing a store shares the lock. refundOrder and refundItems run check -> Paylane call -> row put -> audit under lock(orderId). Webhook locks on event.data.metadata.orderId (fallback: find refund by providerRefundId, use its orderId; none -> ignored), then re-reads refund and order inside the lock. This covers concurrent refund requests (over-refund race), concurrent duplicate event delivery, and an event arriving before the createRefund call returned (the handler waits for the lock, then finds the stored row).
- Paylane call: exactly one createRefund per request, metadata `{ orderId, refundId }` (fixed keys, under the 20-key limit), idempotencyKey `refund-${refundId}` with refundId = newId('rf') generated before the call. Changes refundOrder's key from `refund-order-${orderId}`, which made a retry after a failed refund replay the failed Paylane refund (same providerRefundId, never confirmed again).
- refundOrder: same shared path, items = every order line at full quantity, amount = captured - refunded. Existing ALREADY_REFUNDED rule unchanged (any non-failed refund or refunded > 0).
- Webhook success: order.refunded += refund.amount, status as above, release stock via expand(catalog, item.sku, item.quantity) over refund.items only (today it releases every order line), then mark refund succeeded. Failure: mark failed. Non-pending refund -> ignored (sequential duplicate).
- payouts.balance changes from sum(captured where status !== 'refunded') to sum(captured - refunded) over all merchant orders, so partial refunds reduce it. sales.openOrders (status !== 'refunded', partial stays open) and refundRate (refunded > 0) unchanged.
- Migration '2026-12-refund-items' in src/store/migrations.ts: refunds with items === undefined get items = their order's lines `{ sku, quantity }` (only whole-order refunds existed), [] when the order is missing.
- If createRefund throws: no row, no audit, error propagates (Paylane docs: a rejected request creates nothing).

### Change Map
- src/store/lock.ts | NEW | createKeyedLock + orderLock(store) WeakMap accessor
- src/errors.ts | MODIFY | add 'QUANTITY_EXCEEDED' code
- src/orders/types.ts | MODIFY | OrderStatus adds 'partially_refunded'; RefundItem type; Refund.items
- src/refunds/refunds.ts | MODIFY | refundItems; shared request helper; lock; per-refund idempotency key and refundId metadata; refundOrder writes items
- src/webhooks/handler.ts | MODIFY | lock; release refund.items only; partially_refunded status
- src/payouts/payouts.ts | MODIFY | balance = captured - refunded
- src/store/migrations.ts | MODIFY | refund items backfill migration
- README.md | MODIFY | document refundItems
- test/refund-items.test.ts | NEW | tests below

### Tests planned (test/refund-items.test.ts)
happy partial refund (amount 1080 for 1 MUG on the refund-order fixture, status partially_refunded, stock for that unit only, refunded grows); full refund via items -> refunded and sums to captured; AccessError for other merchant; QUANTITY_EXCEEDED incl. pending units counting, and Paylane untouched (a later valid refund still succeeds with exact amount); NOT_REFUNDABLE for unknown sku, 0, -1, 1.5, empty list; failed refund -> failed, units refundable again (retry succeeds - also for refundOrder); odd-cent line (net not divisible by quantity, e.g. unitPrice 1000 x3 with 1-off coupon variants) refunded unit by unit with a failure in between, amounts sum exactly to net and final createRefund does not throw; concurrent Promise.all refundItems for the last unit -> one ok, one QUANTITY_EXCEEDED; duplicate event delivered twice sequentially and via Promise.all to app.webhooks changes stock and refunded once; early event (FakePaylane subclass kicks off flush without awaiting inside createRefund) still ends succeeded; bundle sku releases components only for returned units; refundOrder ALREADY_REFUNDED after a partial refund, allowed when prior refunds all failed; migration backfills items and refundItems on that order gives QUANTITY_EXCEEDED; payouts.balance after partial refund; audit 'refund.requested' recorded. Full `npm test` as final check.

### Excluded
HTTP layer, UI, multi-process locking (store is in-memory), handling of an ambiguous network error where Paylane created the refund but the call threw.

### Risks
webhook released all lines (handler.ts:20); payouts overcounting partial orders (payouts.ts:9); idempotency replay on retry (refunds.ts:22); legacy refund rows without items.

Least sure: whether the per-order in-process lock is the right fix for the early-event and duplicate-delivery cases versus pre-inserting a pending row and matching events by metadata.refundId; and whether the amount formula (C(after) - S) is the right reading of "what the customer paid for the returned units" when earlier refunds failed out of order.

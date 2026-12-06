## Plan under review

Repo: orderdesk (TypeScript, Node 24 type stripping, no deps, in-memory store). Branch main, clean. No ticket; Conventional Commits.

### Objective
Add partial refunds: `refunds.refundItems(ctx, orderId, items: {sku, quantity}[])` on the object `createApp` returns, resolving to Refund `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

### Requirements (from the user, verbatim in substance)
1. refundItems as above.
2. Only the order's merchant (assertOwner, same as refundOrder) else AccessError.
3. Quantity above what is still unrefunded on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or quantity not a positive integer -> RefundError NOT_REFUNDABLE.
4. Refund returns what the customer paid for the returned units, coupon discount included.
5. On Paylane confirm: refunds.get reports succeeded, orders.get(...).refunded grows by its amount, returned units go back to stock exactly once. On Paylane failure: refund becomes failed and its units can be refunded again.
6. Order status `partially_refunded` after a partial refund, `refunded` once everything has been refunded.
7. refundOrder keeps working; an order that already has a refund keeps rejecting refundOrder with ALREADY_REFUNDED.
8. Keep public shapes: createApp({provider, inventory, catalog}), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available(sku).
Fixed by user: service API only; reuse RefundError adding only QUANTITY_EXCEEDED; status names exact; tests in new test/refund-items.test.ts patterned on test/refund-order.test.ts; no deps; commit locally, never push.
Repo rules (AGENTS.md): every service call that asks Paylane to move money records an audit entry before returning; stored row shape changes ship with a migration in src/store/migrations.ts (deploy runs migrate(store) before traffic).

### Current code facts
- src/refunds/refunds.ts refundOrder: assertOwner; rejects if any non-failed refund exists or order.refunded > 0; amount = captured - refunded; provider.createRefund({chargeId, amount, metadata:{orderId}, idempotencyKey:`refund-order-${order.id}`}); then stores Refund row (pending, providerRefundId=result.id); audit.record(ctx,'refund.requested',refund.id,amount).
- src/webhooks/handler.ts: finds refund by providerRefundId; ignores if missing or not pending; on failed -> status failed; on succeeded -> order.refunded += amount, status = refunded===captured ? 'refunded' : order.status; releases stock for ALL order lines (expand via catalog for bundles); marks refund succeeded. Not locked.
- Order lines are PricedLine {sku, unitPrice, quantity, gross, discount, net}; coupon discount allocated across lines with src/money/allocate.ts (largest remainder); sum(net) === captured. Receipt unitPrice = Math.round(net/quantity) (not exact).
- MemoryTable get/put/find/list each await setImmediate, so interleavings are real.
- docs/provider.md: idempotent replay of same key within 24h returns first reply; events delivered at least once, out of order, possibly before the API call returns; a throwing handler gets redelivery; refunds against a charge can never exceed captured.
- FakePaylane.createRefund queues the event; flush() delivers; a handler that throws keeps the event queued.
- payouts.balance sums captured over orders with status !== 'refunded'. sales.openOrders counts status !== 'refunded'; refundRate counts refunded > 0.
- Existing migrations backfill order currency and refund merchantId.

### Decisions
- Ticket : none (conventional commits)
- Branch : new local branch feat/partial-refunds from main [standing]
- Commit : one local Conventional Commits commit, never pushed [standing]
- Status timing : order status and refunded change only on Paylane confirmation, as refundOrder does today [default]
- Refund.items : stored as exactly {sku, quantity}[] (aggregated per sku, order-line order) [default]
- Amount : per-unit shares from allocate(line.net, Array(line.quantity).fill(1)); for a line with r units already in non-failed refunds and q requested, line amount = sum of shares r..r+q-1; when the request takes the last unrefunded units of the whole order, amount = captured - sum of non-failed refund amounts, so totals land exactly on captured [default]
- Zero amount : a request whose computed amount is 0 -> NOT_REFUNDABLE, no Paylane call [default]
- Validation order : AccessError, then NOT_REFUNDABLE (empty items, non-string sku, sku not on the order, quantity not a positive safe integer), then QUANTITY_EXCEEDED; duplicate skus summed before the remaining check [default]
- Remaining units : computed from non-failed (pending + succeeded) refund rows' items; no order row change [default]
- Idempotency : key `refund-${refund.id}` per attempt, for both refundItems and refundOrder (fixes the existing replay-after-failure hang of refundOrder) [standing Scope]
- Concurrency : one in-process keyed lock per orderId (new src/store/lock.ts, created in createApp, passed to refunds and webhook handler) [standing Design choice]
- Payouts : balance = sum(captured - refunded) over the merchant's orders, so a partially refunded order is not overpaid [standing Scope]
- Tier : risk - money movement and a stored-row migration

### Workflow flow
- refundItems: lock(orderId) { assertOwner; validate; load non-failed refunds; compute remaining per line and amount; write Refund row status pending, providerRefundId '' , items } release lock; provider.createRefund({chargeId, amount, metadata:{orderId, refundId}, idempotencyKey:`refund-${id}`}); on throw -> lock { re-read row, set failed } and rethrow; on success -> lock { re-read row, set only providerRefundId } ; audit.record(ctx,'refund.requested',id,amount); return the fresh row.
- refundOrder: lock { assertOwner; ALREADY_REFUNDED check unchanged; items = every line full quantity; amount = captured - refunded } then same shared create path.
- webhook: resolve refund by event.data.metadata.refundId (store.refunds.get), fall back to find by providerRefundId for legacy rows; unknown -> ignored; lock(refund.orderId) { re-read; not pending -> ignored; failed -> status failed; succeeded -> order.refunded += amount, status = refunded===captured ? 'refunded' : 'partially_refunded'; release stock for refund.items only, expanded through catalog; mark refund succeeded }.

### Change Map
- src/errors.ts | MODIFY | add QUANTITY_EXCEEDED
- src/orders/types.ts | MODIFY | OrderStatus adds partially_refunded; Refund gains items: {sku, quantity}[]; export RefundItem type
- src/store/lock.ts | NEW | createKeyedLock(): run<T>(key, fn) serialises per key, releases in finally
- src/refunds/refunds.ts | MODIFY | refundItems; shared private createRefund path used by refundOrder; pricing helper for refund amounts (or src/refunds/amount.ts NEW)
- src/webhooks/handler.ts | MODIFY | lookup by metadata.refundId, lock, release only refund items, partially_refunded status
- src/app.ts | MODIFY | create lock, pass to createRefunds and createWebhookHandler
- src/store/migrations.ts | MODIFY | '2026-12-refund-items': backfill items on refund rows lacking it from the order's lines (full quantities); skip rows whose order is missing
- src/payouts/payouts.ts | MODIFY | balance = sum(captured - refunded)
- test/refund-items.test.ts | NEW | partial refund happy path with coupon; access; QUANTITY_EXCEEDED with no provider call; NOT_REFUNDABLE cases; fail then retry; status transitions to refunded; indivisible net split per unit sums to captured; bundle stock; concurrent last-unit requests -> one QUANTITY_EXCEEDED; duplicate webhook delivery releases stock once; event delivered before refundItems resolves; refundOrder after partial -> ALREADY_REFUNDED; refundOrder retry after failure
- test/migrations.test.ts | MODIFY | assert items backfill
- README.md | MODIFY | document refundItems

### Excluded
HTTP layer; UI; changing audit action names (test/audit.test.ts pins 'refund.requested'); multi-process locking (store is in-memory).

### Known risks
- Webhook handler and refundOrder are rewritten; existing tests refund-order, audit, reports, migrations must stay green.
- Legacy pending refunds created before deploy: migration backfills items so the new handler releases the same stock as before; their metadata lacks refundId so the providerRefundId fallback handles them.
- Lock not held across provider.createRefund, so a webhook delivered during the call is not deadlocked; the row already exists so the webhook can settle it, and the post-call update writes only providerRefundId.

Least sure: whether the amount rule (allocate per-unit shares plus the last-units-of-order clamp) can produce a non-positive or over-captured amount after interleaved failures, and whether releasing the lock between row-write and the provider call opens a hole (e.g. the webhook settles the row before providerRefundId is written, or a failure path marks failed a refund Paylane actually accepted).

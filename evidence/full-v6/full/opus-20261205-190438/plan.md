## Plan under review

Repo: orderdesk (Node 24 type-stripped TypeScript, in-memory store, FakePaylane). Read AGENTS.md, src/, test/refund-order.test.ts.

### Objective
Add `refunds.refundItems(ctx, orderId, items: {sku, quantity}[])` for partial refunds, resolving to a Refund record `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

### Requirements
1. Exposed on the object createApp returns.
2. Owner-only via assertOwner -> AccessError.
3. Quantity above the unrefunded quantity on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or quantity not a positive integer -> RefundError NOT_REFUNDABLE.
4. Amount = what the customer paid for those units, coupon included (line.net based).
5. On refund.succeeded: refunds.get -> succeeded, order.refunded += amount, returned units back to stock exactly once. On refund.failed: status failed, units refundable again.
6. Order status partially_refunded after partial, refunded once everything refunded.
7. refundOrder keeps working; an order with any refund still rejects refundOrder with ALREADY_REFUNDED.
8. Keep public shapes: createApp({provider, inventory, catalog}), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available(sku).

### Decisions
- Ticket : none (conventional commits)
- Items shape : each Refund item is { sku, quantity, amount } [user]
- Tests : node:test in new test/refund-items.test.ts patterned on test/refund-order.test.ts [given]
- No HTTP, no new deps, reuse RefundError adding only QUANTITY_EXCEEDED [given]
- Commit locally, Conventional Commits, never push [given]
- Duplicate sku entries or empty items list -> NOT_REFUNDABLE [default]
- Item sku refers to the order line sku (bundle sku); stock release expands through catalog [default]
- Pending refunds count against remaining quantity; failed do not [default]
- Long-term robustness fixes included (see steps) [standing]
- payouts.balance fixed to sum captured - refunded across all orders [standing scope]

### Change Map
- src/errors.ts | MODIFY | add 'QUANTITY_EXCEEDED' to RefundErrorCode
- src/orders/types.ts | MODIFY | OrderStatus adds 'partially_refunded'; RefundItem = { sku, quantity, amount }; Refund gains items: RefundItem[]
- src/lock.ts (or src/store/lock.ts) | NEW | keyed in-process async mutex `withLock(key, fn)`, shared instance created in createApp
- src/refunds/refunds.ts | MODIFY | refundItems; refundOrder records items = every line {sku, quantity, amount: remaining line net}; both run under lock(orderId); both persist the Refund row as pending (providerRefundId '') BEFORE calling Paylane, pass metadata { orderId, refundId } and idempotencyKey `refund-${refund.id}` (fixes refundOrder retry-after-failure replaying the failed reply under the old fixed key `refund-order-${orderId}`); after Paylane returns, re-read the row and put it with providerRefundId (keeping any status the webhook already set); if createRefund throws, mark the row failed and rethrow; audit.record 'refund.requested' before returning
- src/webhooks/handler.ts | MODIFY | find refund by providerRefundId, else by data.metadata.refundId; run under the same lock keyed by orderId; on succeeded: order.refunded += amount, status = every line fully refunded by succeeded refunds ? 'refunded' : 'partially_refunded'; release only refund.items expanded via catalog; mark succeeded. Status guard (only pending is processed) keeps duplicates no-op
- src/app.ts | MODIFY | create one lock, pass to refunds and webhooks
- src/payouts/payouts.ts | MODIFY | balance = sum(captured - refunded) over merchant orders
- src/store/migrations.ts | MODIFY | '2026-12-refund-items': refunds missing items get items from their order lines (sku, quantity, amount=line.net)
- README.md | MODIFY | document refundItems
- test/refund-items.test.ts | NEW | partial refund amounts with coupon, succeeded flow, failed flow re-refundable, QUANTITY_EXCEEDED sends nothing, NOT_REFUNDABLE cases, AccessError, statuses, stock exactly once on duplicate delivery, refundOrder ALREADY_REFUNDED after partial, concurrent refundItems cannot over-refund, sum of partial refunds equals line net
- test/migrations.test.ts | MODIFY | assert items backfill

### Amount algorithm
For each requested item on line L: remainingQty = L.quantity - sum quantities of non-failed refunds' items for L.sku; remainingNet = L.net - sum amounts of those items. If quantity > remainingQty -> QUANTITY_EXCEEDED. amount = quantity === remainingQty ? remainingNet : allocate(remainingNet, [quantity, remainingQty - quantity])[0]. Refund amount = sum of item amounts. All validation happens before any Paylane call.

### Risks
- handler.ts:20 releases all order lines on any refund -> fix to refund.items.
- TOCTOU between quantity check and Paylane call -> per-order lock (single-process only; the store is in-memory).
- Old refund rows lack items -> migration.
- Event may arrive before createRefund returns (docs/provider.md:35) -> pre-persisted row + metadata.refundId lookup.

Least sure: whether holding the per-order lock across the Paylane call while the webhook waits on the same lock can deadlock or reorder writes, and whether the 'refunded' status should key on quantities versus refunded === captured.

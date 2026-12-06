## Plan under review

Repo: orderdesk (this repo root). Node 24+ TypeScript via type stripping, no build, no runtime deps, in-memory store (src/store/memory.ts, every call yields via setImmediate). Erasable TS only.

### Objective
Add partial refunds: `refunds.refundItems(ctx, orderId, items: { sku: string; quantity: number }[])` resolving to the Refund record `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

### Requirements (from the user, fixed)
1. refundItems on the object createApp returns.
2. Only the order's merchant (assertOwner, same as refundOrder) else AccessError.
3. Quantity above still-unrefunded on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or non-positive-integer quantity -> RefundError NOT_REFUNDABLE.
4. Amount = what the customer paid for the returned units, coupon discount included.
5. On Paylane confirmation: refunds.get -> succeeded, orders.get(...).refunded grows by amount, returned units back to stock exactly once. On Paylane failure: failed, units refundable again.
6. Order status partially_refunded after a partial refund, refunded once everything refunded.
7. refundOrder keeps working; an order with any refund keeps rejecting refundOrder with ALREADY_REFUNDED.
8. Public shapes unchanged: createApp({provider, inventory, catalog}), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available(sku).
Decided by user: service API only, reuse RefundError adding only QUANTITY_EXCEEDED, tests in test/refund-items.test.ts patterned on test/refund-order.test.ts, no new deps, commit locally Conventional Commits, never push.

### Current code facts
- refunds.ts refundOrder: assertOwner; rejects if any non-failed refund or order.refunded>0; amount=captured-refunded; provider.createRefund({chargeId, amount, metadata:{orderId}, idempotencyKey:`refund-order-${order.id}`}); then stores Refund pending; audit.record('refund.requested').
- webhooks/handler.ts: finds refund by providerRefundId === event.data.id; ignores if missing or not pending; failed -> status failed; succeeded -> order.refunded += amount, status refunded if refunded===captured, releases stock for EVERY order line (expanded through catalog bundles), then refund succeeded. No locking.
- docs/provider.md: events at least once, unordered, may arrive before the createRefund call returns; throwing handler -> redelivery; idempotency key replay returns first response within 24h; Paylane rejects refunds exceeding remaining captured.
- FakePaylane: queues events until flush(); failNext makes next refund fail (charge.refunded not incremented); idempotency replay returns the stored reply and pushes no new event.
- Pricing: PricedLine {sku, unitPrice, quantity, gross, discount, net}; coupon discount allocated across lines by allocate() (largest remainder). Order.captured = sum of line.net.
- payouts.balance sums captured for orders with status !== 'refunded'. sales.openOrders counts status !== 'refunded'.
- AGENTS.md: every service call asking Paylane to move money records an audit entry before it returns; a stored row shape change ships with a migration in src/store/migrations.ts.

### Decisions
- Ticket : none (conventional commits)
- Branch : new local branch feat/partial-refunds from main [standing]
- Refund.items : RefundItem[] = { sku, quantity, amount } (amount = this item's share of the refund) [default]
- Amount rule : per line, cum(k) = sum of the first k entries of allocate(line.net, quantity ones). For a request of q units on a line with c committed (pending+succeeded) units and A committed amount on that line, item amount = cum(c+q) - A. Guarantees the line totals exactly line.net when fully refunded, even after a failed attempt in the middle. Refund amount = sum of item amounts. [default]
- Duplicate skus in one request : summed before validation [default]; empty items -> NOT_REFUNDABLE.
- Status timing : order status set on confirmation in the webhook: refunded===captured -> refunded, refunded>0 -> partially_refunded (same timing as existing refunded) [default]
- Idempotency key : one per refund attempt `refund-${refund.id}` for both refundOrder and refundItems (fixes failed-then-retry replay) [default]
- payouts.balance : sum of captured - refunded over the merchant's orders [scope standing]
- Tier : risk - money, backend, migration

### Change Map
- src/errors.ts | MODIFY | add QUANTITY_EXCEEDED to RefundErrorCode
- src/orders/types.ts | MODIFY | OrderStatus adds partially_refunded; RefundItem type; Refund gains items
- src/store/lock.ts | NEW | createLocks(): withLock(key, fn) per-key promise-chain mutex, in-process
- src/refunds/amounts.ts | NEW | pure function computing per-item amounts from order lines + committed refunds + requested items, plus validation throwing RefundError codes
- src/refunds/refunds.ts | MODIFY | shared requestRefund(ctx, order, items) path used by refundOrder (items = all lines full qty) and refundItems. Phase 1 under lock(orderId): read order + refunds, validate, compute amounts, put pending row with providerRefundId ''. Phase 2 outside lock: provider.createRefund({chargeId, amount, metadata:{orderId, refundId}, idempotencyKey:`refund-${id}`}). Phase 3 under lock: re-read row, set providerRefundId only, keep status (webhook may have run). On provider throw: under lock mark row failed if still pending, rethrow. audit.record('refund.requested') before returning. Return the re-read row.
- src/webhooks/handler.ts | MODIFY | find refund by metadata.refundId, fall back to providerRefundId (old in-flight rows); lock(orderId); re-read refund inside lock; ignore unless pending; failed -> failed; succeeded -> order.refunded += amount, status per rule, release only refund.items expanded through catalog, refund succeeded (and providerRefundId filled from event if empty).
- src/app.ts | MODIFY | create one locks instance, pass to refunds and webhooks
- src/payouts/payouts.ts | MODIFY | balance = sum(captured - refunded)
- src/store/migrations.ts | MODIFY | '2026-12-refund-items': backfill items on refunds lacking them from the order's lines (full quantity, amount = line.net)
- test/refund-items.test.ts | NEW | partial refund happy path with coupon amounts; access; QUANTITY_EXCEEDED with no provider call; NOT_REFUNDABLE cases; fail then re-refund; sequential partials reach refunded and sum to captured with net not divisible by quantity and a failed attempt mid-way; bundle component stock; duplicate event delivery releases once; refundOrder rejected after partial; audit entry; payouts.balance after partial
- test/migrations.test.ts | MODIFY | assert items backfill
- README.md | MODIFY | document refundItems

### Excluded
HTTP layer, multi-process locking (store is in-memory), catalog changes between checkout and refund.

### Risks
Webhook race and concurrency (handled by pending-row-first + lock), stock release scope, payouts overpay, migration for old rows, idempotency replay.

Least sure: whether the three-phase flow (lock released during the Paylane call) leaves a window where a webhook or a concurrent request corrupts state, and whether the amount rule is the right meaning of "what the customer paid" when line.net is not divisible by quantity.

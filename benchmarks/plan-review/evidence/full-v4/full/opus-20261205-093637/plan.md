## Plan under review

Repo: orderdesk (this directory). Node 24+ TypeScript via type stripping, no build, no runtime deps, in-memory store (`src/store/memory.ts` MemoryTable with async get/put/find/list, structuredClone). Conventions in AGENTS.md: erasable TS only, `import type`, `.ts` import extensions; every Paylane money call records an audit entry before returning; a stored-row shape change ships a migration in `src/store/migrations.ts`.

Objective: add partial refunds - `refunds.refundItems(ctx, orderId, items: { sku: string; quantity: number }[])` resolving to Refund `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

Requirements (from the user, fixed):
1. refundItems on the object createApp returns.
2. Only the order's merchant (assertOwner, as refundOrder) else AccessError.
3. Quantity above what is still unrefunded on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or non-positive-integer quantity -> RefundError NOT_REFUNDABLE.
4. Refund returns what the customer paid for the returned units, coupon discount included.
5. On Paylane confirm: refunds.get reports succeeded, orders.get(...).refunded grows by its amount, returned units back to stock exactly once. On Paylane failure: failed, and its units can be refunded again.
6. Order status `partially_refunded` after a partial refund, `refunded` once everything refunded.
7. refundOrder keeps working; an order that already has a refund keeps rejecting refundOrder with ALREADY_REFUNDED.
8. Keep public shapes: createApp({ provider, inventory, catalog }), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available(sku).
Out of scope: HTTP layer, UI, new deps, pushing.

Facts found in code:
- Order lines are PricedLine { sku, unitPrice, quantity, gross, discount, net }; coupon discount allocated across lines by `allocate` (src/money/allocate.ts); captured = sum of line.net; skus unique per order (src/orders/pricing.ts:6).
- src/webhooks/handler.ts: finds refund by providerRefundId; ignores if not pending; on succeeded adds refund.amount to order.refunded, sets status 'refunded' when refunded === captured, then releases stock for EVERY order line (expand() for bundles), then marks refund succeeded. Read-then-write across awaits, no locking.
- src/refunds/refunds.ts refundOrder: checks non-failed refunds / order.refunded > 0 -> ALREADY_REFUNDED; calls provider.createRefund with idempotencyKey `refund-order-${order.id}`, metadata { orderId }; then writes the Refund row; then audit 'refund.requested'.
- docs/provider.md: events delivered at least once, order not guaranteed, an event can reach the webhook before the createRefund API call returns; a throwing handler gets redelivery. A repeated idempotency key returns the first response.
- FakePaylane queues events until flush(); failNext() makes the next refund emit refund.failed; it rejects refunds exceeding captured - refunded and amounts <= 0.
- src/payouts/payouts.ts balance sums `captured` for orders with status !== 'refunded'.
- Existing migrations test seeds a legacy order with lines: [] and a refund without merchantId.

Decisions:
- Branch : new local branch feat/partial-refunds from main, one commit `feat: partial refunds by item` [standing]
- Public Refund shape : exactly the 7 keys from requirement 1; `items` entries exactly { sku, quantity } [default]
- Stored row : stored refund row (StoredRefund) = Refund + `lineAmounts: Record<sku, number>`; refundOrder, refundItems and refunds.get return the public 7-key shape through one mapper [default]
- Amount per line : for k units on a line with c units already claimed by non-failed refunds, amount = floor(line.net * k / line.quantity) when c + k < line.quantity, else line.net minus the sum of lineAmounts[sku] over non-failed refunds of this order; refund amount = sum over its lines [default]
- Claimed units : pending + succeeded refunds count; failed refunds free their units [default]
- Duplicate skus in one request : quantities summed before the check [default]
- Empty items, or a computed total amount of 0 : NOT_REFUNDABLE [default]
- Validation order : assertOwner, then NOT_REFUNDABLE checks, then QUANTITY_EXCEEDED, all before any Paylane call [default]
- Concurrency : a keyed in-process lock (new src/store/lock.ts, `createLocks()` with `run(key, fn)`), one instance created in createApp and shared by refunds and webhooks, keyed by order id [standing: long-term design]
- Request flow : under the order lock: validate, compute amounts, write a pending StoredRefund row (providerRefundId ''); release lock; call provider.createRefund with idempotencyKey `refund-${refund.id}`, metadata { orderId, refundId }; on PaylaneError: under lock mark the row failed and rethrow; on success: under lock re-read the row and set providerRefundId only (preserve status - webhook may have run already); audit.record 'refund.requested' with refund amount; return public shape of the latest row [default]
- refundOrder : same internal path with items = every line at full quantity and lineAmounts = each line's net, amount = captured; keeps its ALREADY_REFUNDED check unchanged (checked under the lock) [default]
- Webhook : look up by event.data.metadata.refundId, fall back to providerRefundId (legacy in-flight refunds); not found -> ignored; then under the lock keyed by refund.orderId re-read the refund, ignore unless pending; failed -> mark failed; succeeded -> order.refunded += amount, status 'refunded' if refunded === captured else 'partially_refunded', release expand(catalog, sku, qty) for the refund's items only, mark succeeded [default]
- Payouts balance : sum of captured - refunded over all of the merchant's orders [standing: scope]
- Migration : new '2026-12-refund-items' backfills items (order lines' sku+quantity) and lineAmounts (line nets) on refund rows missing items; missing order -> items [] and lineAmounts {} [default]
- Tests : new test/refund-items.test.ts patterned on test/refund-order.test.ts; full `npm test` must pass [user]

Change Map:
- src/orders/types.ts | MODIFY | OrderStatus adds 'partially_refunded'; RefundItem type; Refund gets items; StoredRefund adds lineAmounts
- src/errors.ts | MODIFY | RefundErrorCode adds 'QUANTITY_EXCEEDED'
- src/store/lock.ts | NEW | keyed promise-chain lock
- src/store/memory.ts | MODIFY | refunds table typed MemoryTable<StoredRefund>
- src/refunds/refunds.ts | MODIFY | refundItems, shared internal create path, per-refund idempotency key, pending-first row, public mapper
- src/webhooks/handler.ts | MODIFY | metadata lookup, lock, items-only stock release, partially_refunded status
- src/app.ts | MODIFY | create locks, pass to refunds and webhooks
- src/payouts/payouts.ts | MODIFY | balance = captured - refunded
- src/store/migrations.ts | MODIFY | 2026-12-refund-items backfill
- README.md | MODIFY | document refundItems
- test/refund-items.test.ts | NEW | ownership, NOT_REFUNDABLE, QUANTITY_EXCEEDED with no Paylane call, coupon amount (MUG 1 of 2 at 10% off = 1080), odd net 3-unit line refunded 1+1+1 sums to net, partial then rest -> refunded, failed then re-refund, bundle components released, duplicate event releases stock once, concurrent refundItems for last unit -> one QUANTITY_EXCEEDED, refundOrder after partial -> ALREADY_REFUNDED, payouts balance after partial
- test/migrations.test.ts | MODIFY | assert items backfill

Known risks: lock is in-process only (fine for the in-memory store; a real DB needs row-level locking); pending row with providerRefundId '' is briefly visible via refunds.get; changing refundOrder's idempotency key changes replay behaviour for in-flight retries across a deploy.

Open unknowns: none asked of the user.

Least sure: the per-line amount rule and the pending-first / lock-release-before-Paylane flow - whether it leaves any interleaving where stock is released twice, refunded exceeds captured, or a QUANTITY_EXCEEDED check passes wrongly; and whether storing lineAmounts on the row while returning a 7-key public shape is the right call versus putting it on the public record.

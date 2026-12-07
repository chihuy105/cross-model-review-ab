## Plan under review

Repo: orderdesk (Node 24 TypeScript via type stripping, no deps, node:test). Library-style service; createApp in src/app.ts wires orders, refunds, webhooks, payouts, sales, audit.

### Objective
Add refunds.refundItems(ctx, orderId, items: {sku, quantity}[]) returning Refund { id, orderId, merchantId, amount, items, status, providerRefundId }.

### Requirements (from the user, verbatim intent)
1. refundItems on the object createApp returns.
2. Only the order's merchant (assertOwner, as refundOrder); else AccessError.
3. Quantity above still-unrefunded on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or non-positive-integer quantity -> RefundError NOT_REFUNDABLE.
4. Refund returns what the customer paid for returned units, coupon discount included (PricedLine.net already includes the allocated coupon discount).
5. On Paylane refund.succeeded: refunds.get -> succeeded, orders.get().refunded grows by amount, returned units go back to stock exactly once. On refund.failed: failed, units refundable again.
6. Order status partially_refunded after a partial refund, refunded once everything refunded.
7. refundOrder keeps working; an order with any refund keeps rejecting refundOrder with ALREADY_REFUNDED.
8. Keep public shapes: createApp({provider, inventory, catalog}), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available(sku).
Fixed: reuse RefundError (add only QUANTITY_EXCEEDED), status names exact, tests in new test/refund-items.test.ts patterned on test/refund-order.test.ts, no new deps, commit locally, never push.

### Current code facts
- src/refunds/refunds.ts refundOrder: assertOwner; rejects if any non-failed refund or order.refunded>0; calls provider.createRefund({chargeId, amount: captured-refunded, metadata:{orderId}, idempotencyKey:`refund-order-${order.id}`}); THEN store.refunds.put(pending row with providerRefundId); audit.record('refund.requested').
- src/webhooks/handler.ts: finds refund by providerRefundId; ignores if missing or not pending; failed -> put status failed; succeeded -> order.refunded += amount, status = refunded===captured ? 'refunded' : order.status, then releases stock for EVERY order line via expand(catalog, sku, qty), then put refund succeeded.
- FakePaylane: events queued until flush(); handler exceptions requeue; idempotencyKey replays first reply (including a failed one); rejects amount <=0 or over remaining charge.
- docs/provider.md: at-least-once delivery, unordered, event can arrive before the createRefund call returns; metadata echoed on events.
- MemoryTable get/put/find/list each await setImmediate and structuredClone rows; no delete; no transactions.
- payouts.balance sums captured for orders with status !== 'refunded'.
- receipt.unitPrice = Math.round(net/quantity).
- migrations.ts: list of {id, run(store)}; AGENTS.md requires a migration for any stored row shape change.

### Plan (one milestone, one commit, new branch feat/partial-refunds from main)
Change Map:
- src/errors.ts | MODIFY | add 'QUANTITY_EXCEEDED' to RefundErrorCode.
- src/orders/types.ts | MODIFY | OrderStatus adds 'partially_refunded'; Refund gains items: {sku, quantity}[]; new RefundRow = Refund & { lineAmounts: Record<string, number> } as stored shape.
- src/store/memory.ts | MODIFY | refunds table typed MemoryTable<RefundRow>.
- src/store/lock.ts | NEW | createKeyedLock(): withLock(key, fn) serialising async fns per key (in-process promise chain).
- src/refunds/refunds.ts | MODIFY | shared private createRefund(ctx, order, lines) path used by both methods, run under withLock(order.id):
   * refundItems validation, all before Paylane: items must be non-empty array; each quantity Number.isSafeInteger && >0; sku must be an order line, else NOT_REFUNDABLE; duplicate skus summed; then per line requested <= line.quantity - units in non-failed refunds else QUANTITY_EXCEEDED.
   * amount per line: remainingNet = line.net - sum(lineAmounts[sku] over non-failed refunds); remainingUnits = line.quantity - non-failed units; amount = requested === remainingUnits ? remainingNet : Math.floor(remainingNet * requested / remainingUnits). Total = sum. Total 0 -> RefundError NOT_REFUNDABLE.
   * refundOrder: keeps ALREADY_REFUNDED guard first; items = every line full quantity; amount = captured - refunded (equals sum of nets).
   * write pending row FIRST (id newId('rf'), providerRefundId ''), then provider.createRefund({chargeId, amount, metadata:{orderId, refundId}, idempotencyKey:`refund-${refund.id}`}); on throw mark row failed and rethrow; on success re-read row and put only providerRefundId merged (status may already have moved via early webhook); audit.record('refund.requested', id, amount) before return.
   * public return strips lineAmounts (toRefund helper); refunds.get strips too.
- src/webhooks/handler.ts | MODIFY | lookup by metadata.refundId then providerRefundId; whole handler under the same keyed lock (lock instance created in createApp and passed to both); release only refund.items via expand; order status = all lines fully covered by succeeded refunds ? 'refunded' : 'partially_refunded'; refunded += amount; stays ignored on non-pending.
- src/app.ts | MODIFY | create one lock, pass to refunds and webhooks.
- src/payouts/payouts.ts | MODIFY | balance = sum(captured - refunded) over merchant orders.
- src/store/migrations.ts | MODIFY | '2026-12-refund-items': legacy refund rows without items get items = order lines full qty and lineAmounts = line.net per sku.
- test/refund-items.test.ts | NEW | partial refund with coupon amount; succeeded -> refunded grows, stock back once, status partially_refunded then refunded; failed -> units refundable again; QUANTITY_EXCEEDED sends nothing; NOT_REFUNDABLE for unknown sku / 0 / 1.5 / empty; AccessError; refundOrder ALREADY_REFUNDED after partial; refundItems after refundOrder -> QUANTITY_EXCEEDED; non-divisible net with failure mid-way sums exactly to captured; concurrent Promise.all of two refunds on last unit -> one QUANTITY_EXCEEDED; duplicate concurrent webhook delivery releases stock once; bundle sku partial refund releases components.
- test/migrations.test.ts | MODIFY | assert items backfill.
- test/reports.test.ts | MODIFY or new case | balance after partial refund.
- README.md | MODIFY | refundItems line.
Verification: npm test.

Excluded: HTTP layer, UI, deps, multi-process locking (in-memory store only), refunds of shipping/fees.

Known risks: lock is in-process only; a real DB would need a row lock or conditional write. Early-webhook path: handler finds the row via metadata.refundId while providerRefundId is still ''.

Least sure: whether storing lineAmounts on the row (stripped from the public record) is the right home for per-line amounts, and whether the early-webhook + post-call merge under the lock can deadlock (createRefund is awaited while holding the order lock; the webhook for the same order would wait for it - with FakePaylane events only fire on flush, but a real provider delivering during the call would just queue behind the lock).

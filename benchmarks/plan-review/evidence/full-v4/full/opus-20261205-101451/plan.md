## Plan under review

Repo: orderdesk (TypeScript, Node 24 type stripping, no deps, in-memory MemoryTable store with setImmediate latency on every get/put/find/list, node:test). Read AGENTS.md, src/, test/, docs/provider.md yourself.

### Objective
Add partial refunds: `refunds.refundItems(ctx, orderId, items: {sku, quantity}[])` resolving to the Refund record `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

### Requirements (from the user, fixed)
1. refundItems on the createApp result; items `{ sku: string; quantity: number }[]`.
2. Only the order's merchant (assertOwner, as refundOrder); else AccessError.
3. Quantity above what is still unrefunded on that line -> RefundError QUANTITY_EXCEEDED, nothing sent to Paylane. Unknown sku or quantity not a positive integer -> RefundError NOT_REFUNDABLE.
4. Refund returns what the customer paid for the returned units, coupon discount included.
5. On Paylane confirm: refunds.get -> succeeded, orders.get().refunded grows by its amount, returned units back to stock exactly once. On Paylane failure: failed, units refundable again.
6. Order status partially_refunded after a partial refund, refunded once everything refunded.
7. refundOrder keeps working; an order with a refund keeps rejecting refundOrder with ALREADY_REFUNDED.
8. Public shapes unchanged: createApp({ provider, inventory, catalog }), orders.checkout/get/receipt, refunds.get, FakePaylane flush()/failNext(), Inventory.available(sku).
Decided: service API only; reuse RefundError adding only QUANTITY_EXCEEDED; tests in new test/refund-items.test.ts patterned on test/refund-order.test.ts; no deps; commit locally (new branch feat/partial-refunds from main), Conventional Commits, never push.

### Decisions
- Refund item shape : items stored exactly as `{ sku, quantity }[]`, merged per sku in first-appearance order; no extra fields on Refund [default]
- Held units : pending + succeeded refunds' items count as held; failed ones do not [default]
- Amount : per line, split `line.net` over its units with `allocate(line.net, ones(line.quantity))`; a request for k units on a line where h units are held is priced as the sum of allocation units [h, h+k); when the request takes every unit still unheld on the whole order, amount = order.captured - sum(amount of non-failed refunds); the amount is clamped to captured - heldAmount; a computed amount <= 0 is rejected with NOT_REFUNDABLE before calling Paylane [default]
- Validation order : assertOwner -> items is a non-empty array -> each sku is on the order and quantity is a safe positive integer (NOT_REFUNDABLE) -> summed per-sku quantity <= unheld units (QUANTITY_EXCEEDED) [default]
- Concurrency : new src/store/lock.ts keyed in-process mutex (promise chain per key); validate + write the pending refund row run under lock `order:<id>`; the Paylane call runs outside the lock; the webhook handler takes the same order lock for its read-modify-write [default]
- Row before provider : refund row (status pending, providerRefundId '') is written before createRefund; metadata `{ orderId, refundId }`; idempotencyKey `refund-<refund.id>`; after the call returns, re-read the row and patch only providerRefundId; if createRefund throws, mark the row failed (under lock) and rethrow [default]
- refundOrder : keeps its ALREADY_REFUNDED check, then goes through the same internal path with items = every order line at full quantity; its idempotency key changes from `refund-order-<orderId>` to `refund-<refund.id>` so a retry after a failed refund creates a new Paylane refund [standing: long-term design]
- Webhook : look up refund by event.data.metadata.refundId, else by providerRefundId (legacy rows); unknown -> { ignored: true }; under order lock re-read refund, ignore unless pending; failed -> mark failed; succeeded -> mark refund succeeded, order.refunded += amount, status = 'refunded' when every unit of every line is held by succeeded refunds else 'partially_refunded', release only refund.items via expand(catalog) [default]
- OrderStatus : 'paid' | 'partially_refunded' | 'refunded'
- Migration : `2026-12-refund-items` backfills `items` on refund rows lacking it from the order's lines at full quantity (legacy refunds were whole-order) [default]
- Payouts : balance = sum(captured - refunded) over the merchant's orders (today partial orders would pay out full captured) [standing: scope]
- Audit : refundItems records `refund.requested` with refund id and amount before returning, as refundOrder does
- README : add refundItems line

### Change Map
- src/errors.ts | MODIFY | add QUANTITY_EXCEEDED
- src/orders/types.ts | MODIFY | OrderStatus adds partially_refunded; RefundItem type; Refund.items
- src/store/lock.ts | NEW | keyed in-process mutex
- src/refunds/refunds.ts | MODIFY | refundItems + shared internal request path; refundOrder through it
- src/webhooks/handler.ts | MODIFY | refundId lookup, lock, per-item stock release, status by units
- src/app.ts | MODIFY | create one lock registry, pass to refunds and webhooks, also catalog to refunds if needed
- src/store/migrations.ts | MODIFY | refund items backfill
- src/payouts/payouts.ts | MODIFY | captured - refunded
- test/refund-items.test.ts | NEW | partial refunds suite
- test/migrations.test.ts | MODIFY | assert items backfill
- README.md | MODIFY | document refundItems

### Tests planned (test/refund-items.test.ts)
coupon-inclusive partial amount (fixture from refund-order test: MUG 2x1200, TEE 1x2500, 10% off -> MUG unit 1080); succeeded flow updates refunded, status partially_refunded, stock of returned units only; refunding the rest -> refunded; QUANTITY_EXCEEDED with no Paylane call (wrapper provider counting createRefund); duplicate skus summed; NOT_REFUNDABLE for unknown sku, 0, -1, 1.5, empty list; AccessError for other merchant; failed refund frees units, retry succeeds (both refundItems and refundOrder); duplicate webhook delivery (call app.webhooks twice concurrently with a hand-built event) moves stock/refunded once; concurrent Promise.all for the last unit -> exactly one QUANTITY_EXCEEDED; early event (wrapper PaylaneClient delivering the event inside createRefund) ends succeeded without deadlock; non-divisible net (e.g. net 1000 over 3 units) refunded one unit at a time sums exactly to captured; bundle sku releases components; payouts balance after partial; refundOrder after partial -> ALREADY_REFUNDED.

### Out of scope
HTTP layer; receipt showing refunds; multi-process locking (store is in-memory).

### Known risks
Lock is in-process only. Provider throw marks the row failed even if Paylane may have created the refund on a network-level failure; a late succeeded event for a failed row is ignored.

Least sure: the amount rule when an earlier refund on a line failed while a later one on the same line is pending (allocation windows can overlap; clamping + final-remainder rule is meant to keep the total exact and never above captured), and whether marking a row failed on any createRefund throw is right versus leaving it pending.

## Plan under review

Ticket: none (conventional commits).

### Objective

Let merchants refund selected items of an order instead of only the whole order, through a new `refunds.refundItems(ctx, orderId, items)` service call.

### Requirements

- `refunds.refundItems(ctx, orderId, items: { sku, quantity }[])` resolves to the Refund `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.
- Only the order's merchant can refund it, the same rule `refundOrder` uses; another merchant gets `AccessError`.
- A quantity above what is still unrefunded on that line is rejected with `RefundError` code `QUANTITY_EXCEEDED`, and nothing is sent to Paylane.
- An unknown sku or a quantity that is not a positive integer is rejected with `RefundError` code `NOT_REFUNDABLE`.
- A refund returns what the customer paid for the returned units, coupon discount included.
- When Paylane confirms a refund, it becomes `succeeded`, `order.refunded` grows by its amount, and the returned units go back to stock exactly once.
- When Paylane reports a refund failed, it becomes `failed` and its units can be refunded again.
- The order becomes `partially_refunded` after a partial refund and `refunded` once everything has been refunded.
- `refundOrder` keeps working; an order that already has a refund keeps rejecting `refundOrder` with `ALREADY_REFUNDED`.

### Decisions

- API : service call only, no HTTP layer [request]
- Errors : existing RefundError with new code QUANTITY_EXCEEDED [request]
- Status names : partially_refunded / refunded [request]
- Price per unit : reuse `unitPrice` from src/orders/receipt.ts so a refund matches the receipt [default]
- Tests : node:test file test/refund-items.test.ts patterned on test/refund-order.test.ts [request]
- Commit : local Conventional Commits, no push [standing]
- Dependencies : none added [request]
- Concurrency : a keyed in-process lock per order (new src/store/lock.ts, `createLocks()` -> `withLock(key, fn)`), one instance created in createApp and passed to both createRefunds and createWebhookHandler [default]

### Workflow Flow

- Partial refund: refundItems -> assertOwner -> sum already-refunded units per sku from the order's non-failed refunds -> validate each item -> amount from the receipt's price per unit -> Paylane createRefund -> save the Refund as pending -> return it.
- Locking: the whole `refundItems` body, from `assertOwner` through the Paylane call and the save, runs inside `withLock(order.id, ...)`; `refundOrder` runs its body inside the same lock.
- Confirmation: Paylane `refund.succeeded` -> handler finds the refund by `providerRefundId` -> `order.refunded += amount`, status `partially_refunded` or `refunded` -> release the refunded items to stock -> refund `succeeded`.
- Locking: the whole handler body runs inside `withLock(event.data.metadata.orderId, ...)`, the same keyed lock instance, taken before the refund lookup.
- Failure: Paylane `refund.failed` -> refund `failed`; its units stop counting as refunded.
- Unknown sku, zero or fractional quantity: `RefundError NOT_REFUNDABLE` before any Paylane call.

### Change Map

- src/orders/types.ts | MODIFY | add `RefundItem { sku, quantity }`; `Refund.items: RefundItem[]`; `OrderStatus` gains `partially_refunded`
- src/errors.ts | MODIFY | `RefundErrorCode` gains `QUANTITY_EXCEEDED`
- src/refunds/refunds.ts | MODIFY | add `refundItems`; extract `refundedUnits(order)`; `refundOrder` stores `items` = every line at full quantity
- src/webhooks/handler.ts | MODIFY | restock from `refund.items` instead of every order line, so a partial refund returns only its own units; set `partially_refunded` while the order is not fully refunded
- src/store/lock.ts | NEW | `createLocks()` returning `{ withLock(key, fn) }`, a keyed promise-chain mutex that runs `fn` once the previous holder of `key` is done
- src/app.ts | MODIFY | create one lock instance with `createLocks()` and pass it to `createRefunds` and `createWebhookHandler`
- test/refund-items.test.ts | NEW | partial refund confirmed by flush; QUANTITY_EXCEEDED; other merchant; refund.failed keeps units refundable; refunds of different lines reach `refunded`

### Steps

1. Types and error code in src/orders/types.ts and src/errors.ts.
   - Lock: `createLocks()` in src/store/lock.ts, created once in `createApp` and passed to `createRefunds` and `createWebhookHandler`.
2. `refundedUnits(order)` in src/refunds/refunds.ts: list the order's refunds whose status is not `failed` and sum their `items` quantities per sku.
3. `refundItems(ctx, orderId, items)`: `assertOwner`; `refundedUnits`; for each item find the order line by sku (missing line, non-integer or non-positive quantity -> NOT_REFUNDABLE); `already + quantity > line.quantity` -> QUANTITY_EXCEEDED; amount += `unitPrice(line) * quantity`, reusing `unitPrice` from src/orders/receipt.ts, which already folds in the line's coupon share, so the refund matches the price per unit on the customer's receipt.
4. Call `provider.createRefund({ chargeId: order.chargeId, amount, metadata: { orderId }, idempotencyKey: 'refund-items-<orderId>-<n>' })`, where n is the order's refund count + 1, then save `Refund { items, status: 'pending', providerRefundId: result.id }` and return it, mirroring `refundOrder`.
   - Wrap steps 3 and 4, the whole `refundItems` body including the Paylane call and the save, in `withLock(order.id, async () => { ... })`, so two refunds of one order never overlap.
5. `refundOrder`: same flow as today; set `items` to every line at its full quantity so the handler can restock from `refund.items`.
6. Handler: keep the lookup by `providerRefundId` and the pending-only guard; on `refund.succeeded` replace the loop over the order lines with `for (const item of refund.items) inventory.release(item.sku, item.quantity)`, add the amount to `refunded`, and set status `refunded` when `refunded === captured`, else `partially_refunded`; on `refund.failed` mark the refund failed.
   - Wrap the whole handler body in `withLock(event.data.metadata.orderId, async () => { ... })`, taken before the refund lookup, using the same lock instance as `refundItems`, so event handling and refunds of one order never overlap.
7. Tests in test/refund-items.test.ts with the existing setup pattern (FakePaylane, `await provider.flush()` to deliver events).
8. Verify with `npm test`; commit `feat: partial refunds by line item`.

### Dependency surface

- Paylane client interface and in-memory fake: src/provider/paylane.ts.
- Existing full refund flow: src/refunds/refunds.ts (`refundOrder`); event handling: src/webhooks/handler.ts.
- Price per unit: src/orders/receipt.ts (`unitPrice`); line nets: src/orders/pricing.ts (`priceOrder`).
- Stock: src/inventory/inventory.ts (`release`).
- `createRefunds` and `createWebhookHandler` are wired only in src/app.ts.
- Lock: new src/store/lock.ts, shared by src/refunds/refunds.ts and src/webhooks/handler.ts through src/app.ts.

### Known risks

- `refundOrder` records gain `items`; test/refund-order.test.ts staying green covers that.
- Refund and order rows are written in separate store calls; a crash between them is out of scope for the in-memory store.

### Open unknowns

- None; the request settles API, errors, statuses and tests.

Least sure: whether the per-line validation should reject the whole request when one item fails, or refund the valid items and report the rest (the plan rejects the whole request before calling Paylane).

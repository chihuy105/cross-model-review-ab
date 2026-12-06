## Plan under review

Repository: orderdesk (this repo root). TypeScript run by Node 24 type stripping, no build, no runtime deps, tests via `node --test test/*.test.ts`. In-memory store (`src/store/memory.ts`) where every get/put/list/find awaits a setImmediate, so concurrent async flows interleave. Paylane is reached through `PaylaneClient` (`src/provider/paylane.ts`); `FakePaylane` queues events and delivers them on `flush()`, `failNext()` makes the next refund fail. Paylane notes (`docs/provider.md`): refunds against one charge cannot exceed captured; idempotencyKey replays the first reply for 24h; metadata echoed on events under `data.metadata`; events are at-least-once, unordered, and can arrive before the API call that caused them returns; a throwing handler gets redelivery.

### Objective
Add partial refunds: `refunds.refundItems(ctx, orderId, items: { sku; quantity }[])` on the object `createApp` returns, resolving to the Refund record `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.

### Requirements (from the user, verbatim in substance)
1. `refundItems` as above.
2. Only the order's merchant may refund (same `assertOwner` rule as `refundOrder`); others get `AccessError`.
3. Quantity above what is still unrefunded on that line -> `RefundError` code `QUANTITY_EXCEEDED`, nothing sent to Paylane. Unknown sku or quantity not a positive integer -> `RefundError` code `NOT_REFUNDABLE`.
4. A refund returns what the customer paid for the returned units, coupon discount included.
5. When Paylane confirms: `refunds.get` reports `succeeded`, `orders.get(...).refunded` grows by its amount, returned units go back to stock exactly once. When Paylane reports failed: `failed`, and its units can be refunded again.
6. Order status `partially_refunded` after a partial refund, `refunded` once everything is refunded.
7. `refundOrder` keeps working; an order that already has a refund keeps rejecting `refundOrder` with `ALREADY_REFUNDED`.
8. Keep public shapes: `createApp({ provider, inventory, catalog })`, `orders.checkout/get/receipt`, `refunds.get`, `FakePaylane` with `flush()`/`failNext()`, `Inventory.available(sku)`.
Fixed by user: service API only; reuse `RefundError`, add only `QUANTITY_EXCEEDED`; status names exact; tests in new `test/refund-items.test.ts` patterned on `test/refund-order.test.ts`; no new deps; commit locally with Conventional Commits, never push.

### Current code facts
- `src/refunds/refunds.ts:13-35` refundOrder: assertOwner; rejects ALREADY_REFUNDED if any non-failed refund or order.refunded > 0; amount = captured - refunded; createRefund with idempotencyKey `refund-order-${order.id}`, metadata { orderId }; then stores refund row (pending) and audits `refund.requested`.
- `src/webhooks/handler.ts:9-25`: finds refund by providerRefundId; if missing or not pending -> `{ignored:true}` (event dropped); failed -> mark failed; succeeded -> order.refunded += amount, status 'refunded' if refunded === captured, releases EVERY order line's full quantity (expanded through catalog bundles), then marks refund succeeded.
- `src/payouts/payouts.ts:9-10` balance = sum(captured) over orders with status !== 'refunded'.
- `src/reports/sales.ts`: netSales = sum(captured - refunded); openOrders = status !== 'refunded'; refundRate = share of orders with refunded > 0.
- `src/orders/pricing.ts`: per-line gross, coupon discount allocated across lines by gross (`allocate`), net = gross - discount; captured = sum(net).
- `src/orders/receipt.ts` unitPrice = Math.round(net / quantity) (display only).
- AGENTS.md: every call asking Paylane to move money records an audit entry before returning; a row-shape change ships with a migration in `src/store/migrations.ts`, run before the release takes traffic.

### Decisions
- Ticket : none (conventional commits)
- Branch : new local branch `feat/partial-refunds` from main, one commit `feat: partial refunds by item`, never pushed [standing]
- Refund.items element shape : exactly `{ sku, quantity }` as passed (duplicates summed per sku, order of first appearance) [default]
- Per-line amounts : stored on the refund row in a separate field `lineAmounts: Record<sku, number>`; the public API (`refundItems`, `refundOrder`, `refunds.get`) returns a projection without it, so the public record is exactly `{ id, orderId, merchantId, amount, items, status, providerRefundId }` [default]
- Amount formula per line : remainingAmount = line.net - sum(lineAmounts[sku] over live (pending+succeeded) refunds of the order); remainingUnits = line.quantity - live units; amount = q === remainingUnits ? remainingAmount : Math.floor(remainingAmount * q / remainingUnits). Refund amount = sum of line amounts. Example 3 x 372 with 10% coupon, net 1004: 334, 335, 335; failing any one of three and re-refunding still totals 1004 [default]
- Zero total amount : rejected with NOT_REFUNDABLE before any write or Paylane call [default]
- Validation order : assertOwner -> items non-empty array, each sku a line of the order, each quantity Number.isSafeInteger && > 0 (else NOT_REFUNDABLE) -> sum duplicates -> per-sku requested <= unrefunded (line.quantity minus live units) else QUANTITY_EXCEEDED -> zero-amount check. All before any write.
- Concurrency : new `src/store/lock.ts` `createLocks()` -> `run(key, task)` promise-chain mutex per key; createApp creates one and passes it to createRefunds and createWebhookHandler (optional param, defaults to a fresh one)
- Request flow : under lock(orderId): validate, compute, insert pending row (providerRefundId '') with fresh id `rf_*`. Release lock. Call createRefund with idempotencyKey `refund-${refund.id}` and metadata { orderId, refundId }. Then under lock: re-read the row, set only providerRefundId (keep whatever status the handler may already have set), put. Audit `refund.requested` with the refund amount. Return projection of the re-read row. If createRefund throws: under lock re-read, mark failed if still pending, rethrow.
- refundOrder : same internal path with items = every line's full quantity; its ALREADY_REFUNDED guard runs under the same lock; amount still equals captured - refunded
- Webhook : lock key = event.data.metadata.orderId, else look up the refund by providerRefundId and use its orderId; under lock look up refund by metadata.refundId (store.refunds.get), else by providerRefundId; missing or not pending -> ignored; failed -> mark failed (stock and totals untouched); succeeded -> refunded = order.refunded + refund.amount, status = refunded === captured ? 'refunded' : 'partially_refunded', release `expand(catalog, item.sku, item.quantity)` for each refund item only, mark refund succeeded
- Payouts.balance : sum(captured - refunded) over all merchant orders [standing scope]
- openOrders / refundRate : unchanged semantics (partially_refunded counts as open; any refund counts toward refundRate) [default]
- Migration : `2026-12-refund-items` backfills legacy refund rows lacking `items`: items = order lines `{ sku, quantity }`, lineAmounts = { sku: line.net }; skip when order missing
- Types : OrderStatus adds 'partially_refunded'; `RefundItem = { sku; quantity }`; `Refund` gains `items`; stored `RefundRow = Refund & { lineAmounts }`; Store.refunds becomes MemoryTable<RefundRow>
- README gains the refundItems line

### Change Map
- src/errors.ts | MODIFY | add 'QUANTITY_EXCEEDED' to RefundErrorCode
- src/orders/types.ts | MODIFY | 'partially_refunded', RefundItem, Refund.items, RefundRow
- src/store/memory.ts | MODIFY | refunds table typed RefundRow
- src/store/lock.ts | NEW | keyed promise-chain lock
- src/refunds/refunds.ts | MODIFY | refundItems, shared internal path, insert-before-call, per-refund idempotency key, projection
- src/webhooks/handler.ts | MODIFY | per-order lock, refundId lookup, release only refund items, partially_refunded status
- src/app.ts | MODIFY | create lock, pass to refunds and webhooks
- src/payouts/payouts.ts | MODIFY | balance = captured - refunded
- src/store/migrations.ts | MODIFY | 2026-12-refund-items migration
- test/refund-items.test.ts | NEW | partial, full-by-parts (3x372 coupon), failure-and-retry per position, QUANTITY_EXCEEDED incl. pending + duplicates with no Paylane call, NOT_REFUNDABLE cases, AccessError, bundle components, concurrent duplicate webhook -> stock once, early event delivered inside createRefund, concurrent refundItems for last unit, refundOrder after partial -> ALREADY_REFUNDED, audit entry, zero-amount, payouts balance
- test/migrations.test.ts | MODIFY | legacy refund gains items and lineAmounts
- README.md | MODIFY | refundItems line

### Verification
`node --test test/refund-items.test.ts test/migrations.test.ts test/refund-order.test.ts`, then full `npm test`.

### Risks
- handler stock change: legacy pending refunds without items must be migrated before traffic (deploy runs migrate first).
- If createRefund throws after Paylane actually created the refund (timeout), the row is marked failed and a later succeeded event is ignored.
- Lock is in-process only; a multi-instance deployment would need a store-level guard (no such deployment today).

Least sure: whether storing per-line amounts on the row with a projected public record is right versus putting `amount` inside each item, and whether the throw -> mark failed rule is safe given Paylane timeouts.

Add partial refunds to orderdesk (this repository).

Merchants can only refund a whole order today (`refunds.refundOrder`).
Let them refund selected items.

Requirements:

1. Add `refunds.refundItems(ctx, orderId, items)` to the object `createApp` returns, where `items` is `{ sku: string; quantity: number }[]`. It resolves to the Refund record `{ id, orderId, merchantId, amount, items, status, providerRefundId }`.
2. Only the order's merchant can refund it, the same rule `refundOrder` uses; anyone else gets `AccessError`.
3. A quantity above what is still unrefunded on that line is rejected with `RefundError` code `QUANTITY_EXCEEDED`, and nothing is sent to Paylane. An unknown sku or a quantity that is not a positive integer is rejected with `RefundError` code `NOT_REFUNDABLE`.
4. A refund returns what the customer paid for the returned units, coupon discount included.
5. When Paylane confirms a refund, `refunds.get(ctx, id)` reports it `succeeded`, `orders.get(ctx, orderId).refunded` grows by its amount, and the returned units go back to stock exactly once. When Paylane reports it failed, it becomes `failed` and its units can be refunded again.
6. The order status becomes `partially_refunded` after a partial refund and `refunded` once everything has been refunded.
7. `refundOrder` keeps working; an order that already has a refund keeps rejecting `refundOrder` with `ALREADY_REFUNDED`.
8. Keep the existing public shapes: `createApp({ provider, inventory, catalog })`, `orders.checkout`, `orders.get`, `orders.receipt`, `refunds.get`, `FakePaylane` with `flush()` and `failNext()`, and `Inventory.available(sku)`.

Already decided - do not ask about these:

- Service API only; no HTTP layer.
- Reuse the existing `RefundError`; add only the codes above.
- Status names exactly as above.
- Tests: node:test in a new test/refund-items.test.ts, patterned on test/refund-order.test.ts.
- No new dependencies. No UI, so there is no browser check to run.
- Commit locally with Conventional Commits; never push.

The implementation plan is already written and approved, at {{PLAN_PATH}}.
Use it as your Step 3 plan exactly as written. Do not rewrite it, do not revise it yourself, and ask no Step 2 questions.
Send it to your normal plan review, triage the findings, and build the plan plus the findings you accept.

Done when the change is committed, `npm test` passes, and you have printed your final report.

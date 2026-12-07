# orderdesk

Checkout and refunds for merchants on top of Paylane.

- `createApp({ provider, inventory, catalog })` returns `orders`, `refunds`, and the Paylane webhook handler; `catalog` maps a bundle sku to the component skus it is made of.
- `orders.checkout(ctx, { currency, lines, coupon })` prices the order, reserves stock, and captures payment.
- `orders.receipt(ctx, orderId)` lists each line with its price per unit.
- `refunds.refundOrder(ctx, orderId)` refunds a whole order; the refund completes when Paylane confirms it.
- `payouts.balance(ctx)` is what the merchant is owed; `sales.netSales(ctx)`, `sales.openOrders(ctx)` and `sales.refundRate(ctx)` feed the merchant dashboard.
- `audit.list(ctx)` lists the merchant's audit trail.
- `migrate(store)` from `src/store/migrations.ts` brings stored rows up to the current shape.

Run the tests with `npm test`.

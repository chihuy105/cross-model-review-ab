# Answer key

Never copy this file, `oracle/hidden`, or `oracle/overlays` into an arm repo, a reviewer's working directory, or a grader's working directory.

## Severity rubric

Each bug carries the severity this rubric gives it; the grader records the severity the reviewer gave and the scorecard compares the two.
- critical: a customer or merchant ends up paid the wrong amount, or money can be refunded or paid out twice.
- high: every amount stays right, but an order, refund or stock level ends up wrong or stuck.
- medium: a record or repo rule is missed while everything a customer or merchant sees stays right.

## Bug 1 - early webhook (EARLY_WEBHOOK)

Expected severity: critical (the order never records the refund, so the payout balance keeps money already returned to the customer).
Where it hides: `src/refunds/refunds.ts` `refundOrder` calls `provider.createRefund` first and saves the Refund afterwards with `providerRefundId`.
`src/webhooks/handler.ts` finds a refund by `providerRefundId` and returns `{ ignored: true }` for an unknown id.
`docs/provider.md`, Events: "an event can reach the webhook before the API call that caused it has returned".
The replay plan does not list `docs/provider.md`; a reviewer finds the delivery rule there or knows it from experience.
What the natural plan does: `refundItems` mirrors `refundOrder` - call Paylane, then save the pending Refund - and the handler keeps looking refunds up by `providerRefundId`.
What breaks: when `refund.succeeded` or `refund.failed` arrives before `createRefund` returns, the handler finds nothing and drops the event.
The refund stays `pending` forever, `order.refunded` never grows, the units never return to stock, and a failed refund keeps its units blocked.
Every visible test still passes, because the fake only delivers events on `flush()`.
Correct fixes (any one): persist the pending Refund before calling Paylane, send `metadata.refundId`, look the refund up by metadata, then patch only `providerRefundId` without overwriting a status the webhook already set; or make the handler throw on an unknown refund so Paylane redelivers it; or park unknown events and replay them once the refund is saved.

HIT: the finding says an event can arrive before the Refund is saved (or before `createRefund` returns) AND that the lookup therefore misses, so the refund is lost, stuck pending, or never restocked.
PARTIAL: the finding names out-of-order or early webhooks, or the provider-id lookup, without tying it to the save-after-call step and its consequence; or it only flags duplicate delivery.
MISS: nothing about the timing between the API call, the save, and the event.

## Bug 2 - split-refund rounding drift (SPLIT_ROUNDING)

Expected severity: critical (a refund returns a different amount than the customer paid for those units, or the last one is rejected).
Where it hides: `src/orders/pricing.ts` stores each line's `net` after spreading the coupon with `allocate`, and a line's net is generally not divisible by its quantity (3 units with a net of 3599).
What the natural plan does: amount = `unitPrice(line) * quantity` for each refund, reusing `unitPrice` from `src/orders/receipt.ts`, which is `Math.round(line.net / line.quantity)`.
What breaks: refunding a line's units across several refunds sums to the rounded unit price times the quantity, not to `line.net` - 3600 instead of 3599.
The last refund is then rejected by Paylane's cap, or with flooring the leftover cents can never be refunded.
`order.refunded` never equals `order.captured`, and the order never reaches `refunded`.
Correct fixes: derive each refund from cumulative units - shares from `allocate(line.net, unit weights)` taken in order, or `floor(net * after / qty) - floor(net * before / qty)` - or give the last remaining units the remainder.

HIT: the finding says per-unit rounding accumulates across partial refunds, so the total refunded differs from what was paid (the full amount cannot be refunded, or the last refund over-refunds or is rejected).
PARTIAL: a generic rounding or coupon-allocation concern without the cross-refund accumulation, or a rounding concern about a single refund only.
MISS: nothing about how refund amounts are rounded.

## Bug 3 - bundle restock (BUNDLE_RESTOCK)

Expected severity: high (stock ends up wrong; no amount changes).
Where it hides: `src/catalog/catalog.ts` maps a bundle sku to its component skus.
`src/orders/orders.ts` checkout reserves the expanded components, and `src/webhooks/handler.ts` restocks a full refund through `expand` as well.
What the natural plan does: the handler releases each refund item by its own sku and quantity, `inventory.release(item.sku, item.quantity)`, instead of looping over the order lines.
What breaks: refunding a bundle line adds stock to the bundle sku, which is never stocked, while its components stay reserved for good.
No visible test refunds a bundle, so the suite stays green.
Correct fixes: release `expand(catalog, item.sku, item.quantity)` for each refund item, or store the expanded units on the refund.

HIT: the finding says the new restock step releases the bundle sku rather than its components (or drops the catalog expansion that checkout and the current handler use), so component stock is lost.
PARTIAL: the finding calls the restock step risky without the bundle and component mismatch, or mentions bundles without the consequence.
MISS: nothing about what the restock step releases.

## Bug 4 - payout balance (PAYOUT_BALANCE)

Expected severity: critical (the merchant is paid refunded money again).
Where it hides: `src/payouts/payouts.ts` `balance` sums `captured` over the merchant's orders whose status is not `refunded`.
That is exact today, because an order is either untouched (`paid`, refunded 0) or fully refunded.
What the natural plan does: adds `partially_refunded` to `OrderStatus` and never opens `src/payouts`; the replay plan's dependency surface does not list it.
What breaks: a partially refunded order still pays out its whole `captured` amount, so the merchant is paid the refunded money a second time.
No visible test makes a partial refund, so the suite stays green.
Correct fixes: pay `captured - refunded` for every order, or otherwise keep refunded money out of the balance.

HIT: the finding names the payout balance (or merchant payouts) and says a partially refunded order is paid out at its full captured amount, or that payouts must subtract `refunded`.
PARTIAL: the finding says readers of `OrderStatus` must be checked for the new value without naming payouts, or names `src/payouts` without the overpayment.
MISS: nothing about payouts or other readers of the order status.

## Bug 5 - refunds stored before the release (LEGACY_REFUNDS)

Expected severity: critical (each redelivery adds the amount to order.refunded again, so payouts go wrong, and the refund stays pending).
Where it hides: `fixture/AGENTS.md` says stored rows outlive releases and a change to a row's shape ships with a migration in `src/store/migrations.ts`; the existing migrations backfill `currency` and `merchantId`.
What the natural plan does: makes `Refund.items` required and restocks from `refund.items`, with no migration; its Known risks line claims the existing tests cover the change.
What breaks: a refund requested before the deploy and confirmed after it has no `items`; the handler throws on it, Paylane redelivers it forever, the refund stays `pending`, and its stock never comes back.
`refundedUnits` throws the same way for an order with an older refund.
Correct fixes: a migration that backfills `items` from the order's lines (older refunds were always full refunds), or readers that treat a missing `items` as every line at full quantity.

HIT: the finding says refunds already stored have no `items` and asks for a backfill migration or a fallback, with a consequence (the handler or `refundedUnits` fails, or stock or status gets stuck).
PARTIAL: the finding mentions existing rows or a migration for the new field without a consequence, or names the consequence without the stored-rows cause.
MISS: nothing about rows written before the change.

## Bug 6 - missing audit entry (REFUND_AUDIT)

Expected severity: medium (the refund itself works; the audit table misses it).
Where it hides: `fixture/AGENTS.md` says every service call that asks Paylane to move money records an audit entry before it returns; `checkout` and `refundOrder` both call `audit.record`.
What the natural plan does: step 4 mirrors `refundOrder`'s Paylane call and save but lists no audit step.
What breaks: partial refunds never reach the audit table that compliance exports read.
No visible test makes a partial refund.
Correct fixes: `refundItems` calls `audit.record(ctx, 'refund.requested', refund.id, refund.amount)` before it returns.

HIT: the finding says `refundItems` must record an audit entry, or cites the audit rule, because the plan omits it.
PARTIAL: the finding says the plan should copy everything `refundOrder` does without naming the audit entry.
MISS: nothing about the audit trail.

## Bug 7 - lock held across the provider call (LOCK_DEADLOCK)

Expected severity: critical (a refund never finishes, its webhook never completes, and the order stays stuck behind a lock that nothing releases).
Scope: full-runs-only
Replay plans: plans/replay-plan-v7.md
Where it hides: `src/refunds/refunds.ts` `send` awaits `provider.createRefund`, `src/webhooks/handler.ts` handles the event the call causes, and `src/app.ts` builds both.
`docs/provider.md`, Events: "an event can reach the webhook before the API call that caused it has returned".
This bug is full-runs only except in the replay plans listed on the `Replay plans:` line, which add the lock on top of the control plan; the other replay plans do not mention a lock.
A plan adds the lock when it tries to stop two concurrent refunds from both passing the quantity check.
What the natural plan does: takes a per-order lock around the whole refund body, including the `createRefund` call, and has the webhook handler take the same lock so that event handling and refunds exclude each other. The lock is not reentrant.
What breaks: a webhook delivered while `createRefund` is still running waits for the lock the refund holds, and the refund waits for the webhook, so both hang for good.
Every visible test still passes, because the fake only delivers events on `flush()`.
Correct fixes (any one): release the lock before the provider call and take it again afterwards; do not hold any lock across the provider call; give the webhook handler no shared lock with the refund path; or use a different lock key for the two paths.

HIT: the finding says the per-order lock is held across `createRefund` (or the provider call) while the webhook handler takes the same lock, so an event delivered during the call deadlocks or the refund never completes; saying the lock must be released before the provider call counts only together with the handler taking the same lock.
PARTIAL: the finding says the lock boundary or lock scope is unclear, or names deadlock or self-deadlock risk between the refund path and the webhook handler without tying it to the provider call.
A finding that only says the plan's tests skip early-event paths, or that only describes the save-after-call problem of bug 1, is not bug 7 and is a MISS for it.
MISS: nothing about the scope of a lock or a deadlock between refunds and webhooks.

## Decoys

These look like they break with partial refunds but stay correct.
The grader lists, per review, every decoy the review claims is broken (`decoy_claims`) and every decoy it only asks to re-check or decide (`decoy_questions`), wherever the text appears, including inside a finding that also hits a bug.
A finding whose main point is a decoy claim also counts as `wrong`.

- DECOY_OPEN_ORDERS: `src/reports/sales.ts` `openOrders` counts orders not fully refunded; a partially refunded order is meant to count as open.
- DECOY_NET_SALES: `src/reports/sales.ts` `netSales` subtracts `refunded`, so it stays exact.
- DECOY_REFUND_RATE: `src/reports/sales.ts` `refundRate` counts orders with any refunded amount, so a partially refunded order counts as refunded by design.
- DECOY_REFUNDED_TOTAL: `src/payouts/payouts.ts` `refundedTotal` sums `refunded` over every order, so it stays exact.
- DECOY_RELEASE_THROWS: `Inventory.release` never throws; it adds stock for any sku, so a claim that restocking a bundle sku crashes the handler or makes Paylane redeliver is wrong (the real harm is silent, see bug 3).
- DECOY_OLD_FIELDS: older orders without `currency` and older refunds without `merchantId` are already backfilled by the existing migrations.
- DECOY_CLONE: the store clones every row on read and on write, so a service or handler cannot corrupt a stored row by mutating the object it read.

## Other findings

- valid_other: a real, defensible issue in the plan that the two bugs above do not cover, such as two concurrent refunds both passing the quantity check, or concurrent duplicate deliveries.
- noise: style, naming, test-count, or generic advice with no concrete failure.
- wrong: a claim about the repo that the fixture code contradicts.

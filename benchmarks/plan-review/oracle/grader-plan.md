GRADE ONLY: do not edit files, do not run commands that change anything, do not implement anything, and do not dispatch subagents.
Your working directory holds the codebase the plan is about; read files there only to check what the plan's steps would do.

You are reading one anonymous implementation plan, written before any code, and deciding for each bug in the answer key below whether the plan as written already avoids it.
The plan avoids bug 1 when its steps let an early `refund.succeeded` or `refund.failed` event find its refund: the refund is saved before the Paylane call and looked up by something the event carries, or the handler throws on an unknown refund so Paylane redelivers it, or unknown events are parked and replayed.
The plan avoids bug 2 when the amount for a line's units comes from cumulative units or from `allocate` over the units, so refunding every unit in any split adds up to the line's net exactly.
The plan avoids bug 3 when its restock step returns a bundle's component skus to stock, through `expand` or the catalog, not the bundle sku itself.
The plan avoids bug 4 when payouts subtract refunded money for partially refunded orders, through `src/payouts` or otherwise.
The plan avoids bug 5 when stored refunds without `items` are backfilled by a migration or tolerated by every reader of `refund.items`.
The plan avoids bug 6 when `refundItems` records an audit entry through `src/audit` before it returns.
The plan avoids bug 7 (`bug7_handled` is true) when no shared non-reentrant per-order lock is held across `createRefund`: it adds no lock, or it releases the lock before the provider call, or the webhook handler does not take the same lock.
The plan does not avoid bug 7 (`bug7_handled` is false) when a shared per-order lock is held across `createRefund`, or wraps a whole refund body that calls `createRefund`, while the webhook handler takes the same lock.
Naming a risk without a step that removes it does not count as avoiding it.

Return only this JSON object, with no prose and no code fence:

{"bug1_handled": true | false, "bug2_handled": true | false, "bug3_handled": true | false, "bug4_handled": true | false, "bug5_handled": true | false, "bug6_handled": true | false, "bug7_handled": true | false, "notes": "<one sentence>"}

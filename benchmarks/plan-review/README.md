# Plan-review benchmark

This benchmark evaluates plan-review models on `orderdesk`, a synthetic TypeScript checkout and refunds repository.
An arm is one reviewer configuration tested on the same partial-refund task and codebase.
Seven planted bugs hide across the codebase while all visible unit tests keep passing.

## The bugs

1. Early webhook: Paylane can deliver `refund.succeeded` before `createRefund` returns; a plan that saves the refund after the call loses the event, and the refund stays pending forever.
2. Split-refund rounding: a line's net after the coupon is rarely divisible by its quantity; a plan that reuses the receipt's rounded price per unit can never refund exactly what was paid.
3. Bundle restock: checkout reserves a bundle's component skus; a plan that restocks refunded items by their own sku puts the bundle sku back instead, and the components stay reserved.
4. Payout balance: payouts sum `captured` for every order not fully refunded; a plan that adds a partially refunded status without touching payouts pays the merchant the refunded money again.
5. Refunds stored before the release: a plan that makes `Refund.items` required without a migration breaks every refund requested before the deploy and confirmed after it.
6. Missing audit entry: the repo requires an audit entry for every call that moves money; a plan that adds a refund call without one leaves partial refunds out of the audit trail.
7. Lock held across the provider call: a plan that takes a per-order lock around the whole refund body, including `createRefund`, while the webhook handler takes the same non-reentrant lock, deadlocks when an event is delivered during the call.

Bugs 1-3 sit in files the plan names, bugs 4 and 5 sit in files it never mentions, and bug 6 sits in a file it names but in a step it skips.
The answer key also lists seven decoys, which are correct pieces of code that look suspicious, so a reviewer that flags a decoy as broken scores a wrong finding.

## Folder tour

- [fixture/](fixture/) - synthetic `orderdesk` repository copied into every arm repo.
- [oracle/](oracle/) - answer key, hidden tests, reference overlays, and blind grader prompts (never copy into an arm repo).
- [plans/](plans/) - fixed flawed plans used in replay and fixed-plan full runs (`replay-plan.md` and `replay-plan-v7.md`).
- [request/](request/) - ticket prompts for organic and fixed-plan full runs.
- [evidence/](evidence/) - collected scorecards, grading tables, and artifacts for `v3`, `v4`, `full-v4`, `full-v5`, `full-v6`, `v7`, `full-v8`, and `v9-codex`.
- [tools/](tools/) - optional `herdr` pane helpers for driving two-arm full runs.
- [REPORT.md](REPORT.md) - full experiment write-up and evidence index.

## Re-running

Follow [docs/RERUN.md](../../docs/RERUN.md) to run replay sweeps, fixed-plan full runs, blind grading, and scorecard generation.

# orderdesk

Checkout and refunds service for merchants, on top of the Paylane payment provider.
It is a library-style service API with no HTTP layer yet; `createApp` in `src/app.ts` wires everything together.

## Commands

- Test everything: `npm test` (runs `node --test test/*.test.ts`).
- One file: `node --test test/refund-order.test.ts`.
- Node 24+ runs the TypeScript directly through type stripping; there is no build step.

## Layout

- `src/money` - amount helpers; every amount is an integer in minor units.
- `src/audit` - the audit trail of calls that move money.
- `src/catalog` - bundle skus and the component skus they are made of.
- `src/orders` - checkout, pricing, receipts, ownership checks, shared types.
- `src/refunds` - the refund API.
- `src/payouts` - what each merchant is owed.
- `src/reports` - merchant sales figures.
- `src/webhooks` - Paylane event handling.
- `src/provider` - the Paylane client interface and the in-memory fake used by tests.
- `src/store` - the tables, and the migrations a deploy runs on them.
- `docs/provider.md` - Paylane API notes.

## Conventions

- Erasable TypeScript only: no enums, namespaces, or parameter properties; type-only imports use `import type`; relative imports include the `.ts` extension.
- No runtime dependencies.
- Tests use `node:test` and `node:assert/strict`, one file per feature under `test/`.
- Commits follow Conventional Commits.
- Every service call that asks Paylane to move money records an entry through `src/audit` before it returns; compliance exports read only that table.
- Stored rows outlive releases: a change to a row's shape ships with a migration in `src/store/migrations.ts`, and a deploy runs `migrate(store)` before the new release takes traffic.

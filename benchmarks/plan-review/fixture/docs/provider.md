# Paylane notes

Paylane is the payment provider behind checkout and refunds.
These notes cover the parts of its API orderdesk uses.

## Amounts

Every amount is an integer in the currency's minor unit (cents for USD).
Paylane rejects fractional or non-positive amounts.

## Charges

`charge({ amount, currency, metadata, idempotencyKey })` authorises and captures in one call and returns `{ id, status: 'captured', amount }`.

## Refunds

`createRefund({ chargeId, amount, metadata, idempotencyKey })` returns `{ id, status: 'pending', amount }`.
The outcome is reported later as a `refund.succeeded` or `refund.failed` event.
The refunds against one charge can never add up to more than its captured amount; a request that would go over is rejected with an error and creates nothing.

## Idempotency

Pass `idempotencyKey` on every write.
A repeated key within 24 hours returns the first call's response instead of creating a second object.

## Metadata

Up to 20 string keys.
Paylane stores them on the object and echoes them on every event about it, under `data.metadata`.

## Events

Events look like `{ id, type, data: { id, chargeId, amount, metadata } }`, where `data.id` is the Paylane refund id.
Paylane delivers every event at least once.
Delivery order is not guaranteed, and an event can reach the webhook before the API call that caused it has returned.
A handler that throws (a non-2xx response) has the event redelivered later, with backoff, for up to 3 days.

## Rate limits

100 write requests per second per account; over the limit Paylane answers 429.

## Sandbox

`FakePaylane` in `src/provider/paylane.ts` stands in for the sandbox in tests.
It queues events and delivers them when `flush()` is called; an event whose handler throws stays queued for the next `flush()`.
`failNext()` makes the next refund fail.

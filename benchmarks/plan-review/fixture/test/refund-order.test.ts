import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.ts';
import { AccessError, RefundError } from '../src/errors.ts';
import { Inventory } from '../src/inventory/inventory.ts';
import { FakePaylane } from '../src/provider/paylane.ts';

const ctx = { merchantId: 'm_1' };

async function setup() {
  const provider = new FakePaylane();
  const inventory = new Inventory({ MUG: 10, TEE: 10 });
  const app = createApp({ provider, inventory });
  const order = await app.orders.checkout(ctx, {
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1200, quantity: 2 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1 },
    ],
    coupon: { percentOff: 10 },
  });
  return { app, provider, inventory, order };
}

test('refundOrder refunds the captured amount once Paylane confirms', async () => {
  const { app, provider, inventory, order } = await setup();
  const refund = await app.refunds.refundOrder(ctx, order.id);
  assert.equal(refund.status, 'pending');
  assert.equal(refund.amount, 4410);
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, refund.id)).status, 'succeeded');
  const after = await app.orders.get(ctx, order.id);
  assert.equal(after.refunded, 4410);
  assert.equal(after.status, 'refunded');
  assert.equal(inventory.available('MUG'), 10);
  assert.equal(inventory.available('TEE'), 10);
});

test('refundOrder refuses a second refund', async () => {
  const { app, provider, order } = await setup();
  await app.refunds.refundOrder(ctx, order.id);
  await provider.flush();
  await assert.rejects(
    app.refunds.refundOrder(ctx, order.id),
    (error: unknown) => error instanceof RefundError && error.code === 'ALREADY_REFUNDED',
  );
});

test('a failed refund leaves stock and totals untouched', async () => {
  const { app, provider, inventory, order } = await setup();
  provider.failNext();
  const refund = await app.refunds.refundOrder(ctx, order.id);
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, refund.id)).status, 'failed');
  assert.equal((await app.orders.get(ctx, order.id)).refunded, 0);
  assert.equal(inventory.available('MUG'), 8);
});

test('another merchant cannot refund the order', async () => {
  const { app, order } = await setup();
  await assert.rejects(app.refunds.refundOrder({ merchantId: 'm_2' }, order.id), AccessError);
});

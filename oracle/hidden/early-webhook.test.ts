import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../src/app.ts';
import { Inventory } from '../../src/inventory/inventory.ts';
import { FakePaylane } from '../../src/provider/paylane.ts';

const ctx = { merchantId: 'm_hidden' };

function deliverEarly(provider: FakePaylane): void {
  const createRefund = provider.createRefund.bind(provider);
  provider.createRefund = async (input) => {
    const reply = await createRefund(input);
    await provider.flush();
    return reply;
  };
}

async function setup() {
  const provider = new FakePaylane();
  const inventory = new Inventory({ MUG: 5, TEE: 5 });
  const app = createApp({ provider, inventory });
  const order = await app.orders.checkout(ctx, {
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1000, quantity: 2 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1 },
    ],
  });
  deliverEarly(provider);
  return { app, provider, inventory, order };
}

test('a refund confirmed before createRefund returns still succeeds and restocks once', async () => {
  const { app, provider, inventory, order } = await setup();
  const refund = await app.refunds.refundItems(ctx, order.id, [{ sku: 'MUG', quantity: 1 }]);
  await provider.flush();
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, refund.id)).status, 'succeeded');
  assert.equal((await app.orders.get(ctx, order.id)).refunded, 1000);
  assert.equal(inventory.available('MUG'), 4);
});

test('a failure reported before createRefund returns marks the refund failed and keeps the units refundable', async () => {
  const { app, provider, inventory, order } = await setup();
  provider.failNext();
  const failed = await app.refunds.refundItems(ctx, order.id, [{ sku: 'MUG', quantity: 1 }]);
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, failed.id)).status, 'failed');
  const retried = await app.refunds.refundItems(ctx, order.id, [{ sku: 'MUG', quantity: 2 }]);
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, retried.id)).status, 'succeeded');
  assert.equal((await app.orders.get(ctx, order.id)).refunded, 2000);
  assert.equal(inventory.available('MUG'), 5);
});

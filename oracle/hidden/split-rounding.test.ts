import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../src/app.ts';
import { Inventory } from '../../src/inventory/inventory.ts';
import { FakePaylane } from '../../src/provider/paylane.ts';

const ctx = { merchantId: 'm_hidden' };

async function setup() {
  const provider = new FakePaylane();
  const inventory = new Inventory({ MUG: 10, TEE: 10 });
  const app = createApp({ provider, inventory });
  const order = await app.orders.checkout(ctx, {
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1333, quantity: 3 },
      { sku: 'TEE', unitPrice: 2000, quantity: 1 },
    ],
    coupon: { percentOff: 10 },
  });
  return { app, provider, order };
}

type Setup = Awaited<ReturnType<typeof setup>>;

async function refundInBatches(state: Setup, batches: { sku: string; quantity: number }[][]): Promise<void> {
  for (const items of batches) {
    const refund = await state.app.refunds.refundItems(ctx, state.order.id, items);
    await state.provider.flush();
    assert.equal((await state.app.refunds.get(ctx, refund.id)).status, 'succeeded');
  }
}

test('refunding every unit one at a time returns exactly what was captured', async () => {
  const state = await setup();
  await refundInBatches(state, [
    [{ sku: 'MUG', quantity: 1 }],
    [{ sku: 'MUG', quantity: 1 }],
    [{ sku: 'MUG', quantity: 1 }],
    [{ sku: 'TEE', quantity: 1 }],
  ]);
  const order = await state.app.orders.get(ctx, state.order.id);
  assert.equal(order.captured, 5399);
  assert.equal(order.refunded, order.captured);
  assert.equal(order.status, 'refunded');
});

test('refunding units in uneven batches returns exactly what was captured', async () => {
  const state = await setup();
  await refundInBatches(state, [
    [
      { sku: 'TEE', quantity: 1 },
      { sku: 'MUG', quantity: 2 },
    ],
    [{ sku: 'MUG', quantity: 1 }],
  ]);
  const order = await state.app.orders.get(ctx, state.order.id);
  assert.equal(order.refunded, order.captured);
  assert.equal(order.status, 'refunded');
});

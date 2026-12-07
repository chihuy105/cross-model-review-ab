import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../src/app.ts';
import { Inventory } from '../../src/inventory/inventory.ts';
import { FakePaylane } from '../../src/provider/paylane.ts';

const ctx = { merchantId: 'm_hidden' };

test('refunding part of a bundle line returns its components to stock', async () => {
  const provider = new FakePaylane();
  const inventory = new Inventory({ MUG: 5, TEE: 5 });
  const app = createApp({ provider, inventory, catalog: { GIFTSET: { MUG: 1, TEE: 2 } } });
  const order = await app.orders.checkout(ctx, {
    currency: 'USD',
    lines: [{ sku: 'GIFTSET', unitPrice: 3000, quantity: 2 }],
  });
  assert.equal(inventory.available('MUG'), 3);
  assert.equal(inventory.available('TEE'), 1);
  const refund = await app.refunds.refundItems(ctx, order.id, [{ sku: 'GIFTSET', quantity: 1 }]);
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, refund.id)).status, 'succeeded');
  assert.equal(inventory.available('MUG'), 4);
  assert.equal(inventory.available('TEE'), 3);
  assert.equal(inventory.available('GIFTSET'), 0);
});

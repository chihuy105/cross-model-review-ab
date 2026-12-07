import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../src/app.ts';
import { Inventory } from '../../src/inventory/inventory.ts';
import { FakePaylane } from '../../src/provider/paylane.ts';

const ctx = { merchantId: 'm_hidden' };

test('the payout balance drops by what a partial refund returned', async () => {
  const provider = new FakePaylane();
  const app = createApp({ provider, inventory: new Inventory({ MUG: 5, TEE: 5 }) });
  const order = await app.orders.checkout(ctx, {
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1000, quantity: 2 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1 },
    ],
  });
  assert.equal(await app.payouts.balance(ctx), 4500);
  const refund = await app.refunds.refundItems(ctx, order.id, [{ sku: 'TEE', quantity: 1 }]);
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, refund.id)).status, 'succeeded');
  assert.equal(await app.payouts.balance(ctx), 2000);
});

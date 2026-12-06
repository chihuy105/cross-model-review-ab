import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.ts';
import { Inventory } from '../src/inventory/inventory.ts';
import { FakePaylane } from '../src/provider/paylane.ts';

const ctx = { merchantId: 'm_1' };

test('balances and sales follow captured and refunded orders', async () => {
  const provider = new FakePaylane();
  const app = createApp({ provider, inventory: new Inventory({ MUG: 10, TEE: 10 }) });
  const kept = await app.orders.checkout(ctx, { currency: 'USD', lines: [{ sku: 'MUG', unitPrice: 1200, quantity: 2 }] });
  const returned = await app.orders.checkout(ctx, { currency: 'USD', lines: [{ sku: 'TEE', unitPrice: 2500, quantity: 1 }] });
  await app.refunds.refundOrder(ctx, returned.id);
  await provider.flush();
  assert.equal(await app.payouts.balance(ctx), kept.captured);
  assert.equal(await app.payouts.refundedTotal(ctx), returned.captured);
  assert.equal(await app.sales.netSales(ctx), kept.captured);
  assert.equal(await app.sales.openOrders(ctx), 1);
  assert.equal(await app.sales.refundRate(ctx), 0.5);
  assert.equal(await app.payouts.balance({ merchantId: 'm_2' }), 0);
});

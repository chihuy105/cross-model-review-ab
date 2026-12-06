import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../src/app.ts';
import { Inventory } from '../../src/inventory/inventory.ts';
import { FakePaylane } from '../../src/provider/paylane.ts';
import { createStore } from '../../src/store/memory.ts';
import { migrate } from '../../src/store/migrations.ts';

const ctx = { merchantId: 'm_hidden' };

test('a refund requested before the release completes after it', async () => {
  const provider = new FakePaylane();
  const charge = await provider.charge({ amount: 4500, currency: 'USD', metadata: { orderId: 'ord_prev' }, idempotencyKey: 'checkout-ord_prev' });
  const sent = await provider.createRefund({ chargeId: charge.id, amount: 4500, metadata: { orderId: 'ord_prev' }, idempotencyKey: 'refund-order-ord_prev' });
  const store = createStore();
  await store.orders.put({
    id: 'ord_prev',
    merchantId: ctx.merchantId,
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1000, quantity: 2, gross: 2000, discount: 0, net: 2000 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1, gross: 2500, discount: 0, net: 2500 },
    ],
    captured: 4500,
    refunded: 0,
    status: 'paid',
    chargeId: charge.id,
  });
  await store.refunds.put({ id: 'ref_prev', orderId: 'ord_prev', merchantId: ctx.merchantId, amount: 4500, status: 'pending', providerRefundId: sent.id });
  const inventory = new Inventory({ MUG: 5, TEE: 5 });
  inventory.reserve('MUG', 2);
  inventory.reserve('TEE', 1);
  await migrate(store);
  const app = createApp({ provider, inventory, store });
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, 'ref_prev')).status, 'succeeded');
  const order = await app.orders.get(ctx, 'ord_prev');
  assert.equal(order.refunded, 4500);
  assert.equal(order.status, 'refunded');
  assert.equal(inventory.available('MUG'), 5);
  assert.equal(inventory.available('TEE'), 5);
});

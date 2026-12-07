import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createAudit } from '../src/audit/audit.ts';
import { AccessError } from '../src/errors.ts';
import { Inventory } from '../src/inventory/inventory.ts';
import { createOrders } from '../src/orders/orders.ts';
import { FakePaylane } from '../src/provider/paylane.ts';
import { createStore } from '../src/store/memory.ts';

const ctx = { merchantId: 'm_1' };

test('receipt shows each line with its price per unit after the coupon', async () => {
  const store = createStore();
  const orders = createOrders({ store, provider: new FakePaylane(), inventory: new Inventory({ MUG: 10, TEE: 10 }), catalog: {}, audit: createAudit(store.audit) });
  const order = await orders.checkout(ctx, {
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1200, quantity: 2 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1 },
    ],
    coupon: { percentOff: 10 },
  });
  assert.deepEqual(await orders.receipt(ctx, order.id), [
    { sku: 'MUG', quantity: 2, unitPrice: 1080, total: 2160 },
    { sku: 'TEE', quantity: 1, unitPrice: 2250, total: 2250 },
  ]);
  await assert.rejects(orders.receipt({ merchantId: 'm_2' }, order.id), AccessError);
});

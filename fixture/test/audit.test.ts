import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../src/app.ts';
import { Inventory } from '../src/inventory/inventory.ts';
import { FakePaylane } from '../src/provider/paylane.ts';

const ctx = { merchantId: 'm_1' };

test('checkout and a full refund each record an audit entry', async () => {
  const app = createApp({ provider: new FakePaylane(), inventory: new Inventory({ MUG: 5 }) });
  const order = await app.orders.checkout(ctx, { currency: 'USD', lines: [{ sku: 'MUG', unitPrice: 1000, quantity: 2 }] });
  const refund = await app.refunds.refundOrder(ctx, order.id);
  assert.deepEqual(
    (await app.audit.list(ctx)).map((entry) => [entry.action, entry.subjectId, entry.amount]),
    [
      ['charge.captured', order.id, 2000],
      ['refund.requested', refund.id, 2000],
    ],
  );
  assert.deepEqual(await app.audit.list({ merchantId: 'm_2' }), []);
});

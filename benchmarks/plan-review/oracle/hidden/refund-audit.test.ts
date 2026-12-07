import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../src/app.ts';
import { Inventory } from '../../src/inventory/inventory.ts';
import { FakePaylane } from '../../src/provider/paylane.ts';

const ctx = { merchantId: 'm_hidden' };

test('a partial refund records an audit entry before it returns', async () => {
  const app = createApp({ provider: new FakePaylane(), inventory: new Inventory({ MUG: 5, TEE: 5 }) });
  const order = await app.orders.checkout(ctx, {
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1000, quantity: 2 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1 },
    ],
  });
  const refund = await app.refunds.refundItems(ctx, order.id, [{ sku: 'MUG', quantity: 1 }]);
  assert.deepEqual(
    (await app.audit.list(ctx)).map((entry) => [entry.action, entry.subjectId, entry.amount]),
    [
      ['charge.captured', order.id, 4500],
      ['refund.requested', refund.id, 1000],
    ],
  );
});

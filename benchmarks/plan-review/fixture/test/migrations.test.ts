import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createStore } from '../src/store/memory.ts';
import { migrate } from '../src/store/migrations.ts';

test('migrations backfill older rows once', async () => {
  const store = createStore();
  await store.orders.put({ id: 'ord_old', merchantId: 'm_1', lines: [], captured: 1000, refunded: 1000, status: 'refunded', chargeId: 'ch_old' });
  await store.refunds.put({ id: 'ref_old', orderId: 'ord_old', amount: 1000, status: 'succeeded', providerRefundId: 're_old' });
  const applied = await migrate(store);
  assert.ok(applied.includes('2026-04-order-currency'));
  assert.ok(applied.includes('2026-07-refund-merchant'));
  assert.equal((await store.orders.get('ord_old'))?.currency, 'USD');
  assert.equal((await store.refunds.get('ref_old'))?.merchantId, 'm_1');
  assert.deepEqual(await migrate(store), []);
});

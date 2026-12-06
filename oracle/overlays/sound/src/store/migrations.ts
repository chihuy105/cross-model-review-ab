import type { Store } from './memory.ts';

export type Migration = { id: string; run(store: Store): Promise<void> };

export const migrations: Migration[] = [
  {
    id: '2026-04-order-currency',
    async run(store) {
      for (const order of await store.orders.list((row) => row.currency === undefined)) {
        await store.orders.put({ ...order, currency: 'USD' });
      }
    },
  },
  {
    id: '2026-07-refund-merchant',
    async run(store) {
      for (const refund of await store.refunds.list((row) => row.merchantId === undefined)) {
        const order = await store.orders.get(refund.orderId);
        if (order !== undefined) await store.refunds.put({ ...refund, merchantId: order.merchantId });
      }
    },
  },
  {
    id: '2026-12-refund-items',
    async run(store) {
      for (const refund of await store.refunds.list((row) => row.items === undefined)) {
        const order = await store.orders.get(refund.orderId);
        if (order !== undefined) {
          await store.refunds.put({ ...refund, items: order.lines.map((line) => ({ sku: line.sku, quantity: line.quantity })) });
        }
      }
    },
  },
];

export async function migrate(store: Store, list: Migration[] = migrations): Promise<string[]> {
  const applied: string[] = [];
  for (const migration of list) {
    if ((await store.migrations.get(migration.id)) !== undefined) continue;
    await migration.run(store);
    await store.migrations.put({ id: migration.id });
    applied.push(migration.id);
  }
  return applied;
}

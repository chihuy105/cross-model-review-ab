import { expand, type Catalog } from '../catalog/catalog.ts';
import type { Inventory } from '../inventory/inventory.ts';
import type { Locks } from '../locks.ts';
import type { PaylaneEvent } from '../provider/paylane.ts';
import type { Store } from '../store/memory.ts';

export function createWebhookHandler(deps: { store: Store; inventory: Inventory; catalog: Catalog; locks: Locks }) {
  const { store, inventory, catalog, locks } = deps;

  return async function handle(event: PaylaneEvent): Promise<{ ignored: boolean }> {
    const refundId = event.data.metadata.refundId;
    const known =
      refundId !== undefined
        ? await store.refunds.get(refundId)
        : await store.refunds.find((row) => row.providerRefundId === event.data.id);
    if (known === undefined) return { ignored: true };
    return locks.run(known.orderId, async () => {
      const refund = await store.refunds.get(known.id);
      if (refund === undefined || refund.status !== 'pending') return { ignored: true };
      if (event.type === 'refund.failed') {
        await store.refunds.put({ ...refund, status: 'failed' });
        return { ignored: false };
      }
      const order = await store.orders.get(refund.orderId);
      if (order === undefined) return { ignored: true };
      const refunded = order.refunded + refund.amount;
      await store.orders.put({ ...order, refunded, status: refunded === order.captured ? 'refunded' : 'partially_refunded' });
      for (const item of refund.items) {
        for (const unit of expand(catalog, item.sku, item.quantity)) inventory.release(unit.sku, unit.quantity);
      }
      await store.refunds.put({ ...refund, status: 'succeeded' });
      return { ignored: false };
    });
  };
}

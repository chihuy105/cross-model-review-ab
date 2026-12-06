import type { Ctx } from '../orders/types.ts';
import type { Store } from '../store/memory.ts';

export function createPayouts(deps: { store: Store }) {
  const { store } = deps;

  return {
    async balance(ctx: Ctx): Promise<number> {
      const orders = await store.orders.list((order) => order.merchantId === ctx.merchantId && order.status !== 'refunded');
      return orders.reduce((sum, order) => sum + order.captured, 0);
    },

    async refundedTotal(ctx: Ctx): Promise<number> {
      const orders = await store.orders.list((order) => order.merchantId === ctx.merchantId);
      return orders.reduce((sum, order) => sum + order.refunded, 0);
    },
  };
}

export type Payouts = ReturnType<typeof createPayouts>;

import type { Ctx } from '../orders/types.ts';
import type { Store } from '../store/memory.ts';

export function createSalesReport(deps: { store: Store }) {
  const { store } = deps;

  return {
    async netSales(ctx: Ctx): Promise<number> {
      const orders = await store.orders.list((order) => order.merchantId === ctx.merchantId);
      return orders.reduce((sum, order) => sum + order.captured - order.refunded, 0);
    },

    async openOrders(ctx: Ctx): Promise<number> {
      const orders = await store.orders.list((order) => order.merchantId === ctx.merchantId && order.status !== 'refunded');
      return orders.length;
    },

    async refundRate(ctx: Ctx): Promise<number> {
      const orders = await store.orders.list((order) => order.merchantId === ctx.merchantId);
      if (orders.length === 0) return 0;
      return orders.filter((order) => order.refunded > 0).length / orders.length;
    },
  };
}

export type SalesReport = ReturnType<typeof createSalesReport>;

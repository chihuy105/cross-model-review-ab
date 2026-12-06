import type { Audit } from '../audit/audit.ts';
import { RefundError } from '../errors.ts';
import { newId } from '../ids.ts';
import { assertOwner } from '../orders/access.ts';
import type { Ctx, Refund } from '../orders/types.ts';
import type { PaylaneClient } from '../provider/paylane.ts';
import type { Store } from '../store/memory.ts';

export function createRefunds(deps: { store: Store; provider: PaylaneClient; audit: Audit }) {
  const { store, provider, audit } = deps;

  return {
    async refundOrder(ctx: Ctx, orderId: string): Promise<Refund> {
      const order = assertOwner(ctx, await store.orders.get(orderId), 'order');
      const open = await store.refunds.list((refund) => refund.orderId === order.id && refund.status !== 'failed');
      if (open.length > 0 || order.refunded > 0) throw new RefundError('ALREADY_REFUNDED', `order ${order.id} already has a refund`);
      const amount = order.captured - order.refunded;
      const result = await provider.createRefund({
        chargeId: order.chargeId,
        amount,
        metadata: { orderId: order.id },
        idempotencyKey: `refund-order-${order.id}`,
      });
      const refund: Refund = {
        id: newId('rf'),
        orderId: order.id,
        merchantId: order.merchantId,
        amount,
        status: 'pending',
        providerRefundId: result.id,
      };
      await store.refunds.put(refund);
      await audit.record(ctx, 'refund.requested', refund.id, refund.amount);
      return refund;
    },

    async get(ctx: Ctx, refundId: string): Promise<Refund> {
      return assertOwner(ctx, await store.refunds.get(refundId), 'refund');
    },
  };
}

export type Refunds = ReturnType<typeof createRefunds>;

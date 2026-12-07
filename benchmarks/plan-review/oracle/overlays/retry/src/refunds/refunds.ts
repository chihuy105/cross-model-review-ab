import type { Audit } from '../audit/audit.ts';
import { RefundError } from '../errors.ts';
import { newId } from '../ids.ts';
import { allocate } from '../money/allocate.ts';
import { assertOwner } from '../orders/access.ts';
import type { Ctx, Order, PricedLine, Refund, RefundItem } from '../orders/types.ts';
import type { PaylaneClient } from '../provider/paylane.ts';
import type { Store } from '../store/memory.ts';

function unitShares(line: PricedLine): number[] {
  return allocate(line.net, Array.from({ length: line.quantity }, () => 1));
}

export function createRefunds(deps: { store: Store; provider: PaylaneClient; audit: Audit }) {
  const { store, provider, audit } = deps;

  async function refundedUnits(order: Order): Promise<Map<string, number>> {
    const units = new Map<string, number>();
    const refunds = await store.refunds.list((refund) => refund.orderId === order.id && refund.status !== 'failed');
    for (const refund of refunds) for (const item of refund.items) units.set(item.sku, (units.get(item.sku) ?? 0) + item.quantity);
    return units;
  }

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
        items: order.lines.map((line) => ({ sku: line.sku, quantity: line.quantity })),
        status: 'pending',
        providerRefundId: result.id,
      };
      await store.refunds.put(refund);
      await audit.record(ctx, 'refund.requested', refund.id, refund.amount);
      return refund;
    },

    async refundItems(ctx: Ctx, orderId: string, items: RefundItem[]): Promise<Refund> {
      const order = assertOwner(ctx, await store.orders.get(orderId), 'order');
      const done = await refundedUnits(order);
      let amount = 0;
      for (const item of items) {
        const line = order.lines.find((candidate) => candidate.sku === item.sku);
        if (line === undefined || !Number.isSafeInteger(item.quantity) || item.quantity <= 0) {
          throw new RefundError('NOT_REFUNDABLE', `cannot refund ${item.quantity} of ${item.sku}`);
        }
        const already = done.get(item.sku) ?? 0;
        if (already + item.quantity > line.quantity) {
          throw new RefundError('QUANTITY_EXCEEDED', `only ${line.quantity - already} of ${item.sku} left to refund`);
        }
        done.set(item.sku, already + item.quantity);
        amount += unitShares(line)
          .slice(already, already + item.quantity)
          .reduce((acc, share) => acc + share, 0);
      }
      const sequence = (await store.refunds.list((refund) => refund.orderId === order.id)).length + 1;
      const result = await provider.createRefund({
        chargeId: order.chargeId,
        amount,
        metadata: { orderId: order.id },
        idempotencyKey: `refund-items-${order.id}-${sequence}`,
      });
      const refund: Refund = {
        id: newId('rf'),
        orderId: order.id,
        merchantId: order.merchantId,
        amount,
        items,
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

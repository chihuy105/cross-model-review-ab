import type { Audit } from '../audit/audit.ts';
import { expand, type Catalog, type StockUnit } from '../catalog/catalog.ts';
import { newId } from '../ids.ts';
import type { Inventory } from '../inventory/inventory.ts';
import type { PaylaneClient } from '../provider/paylane.ts';
import type { Store } from '../store/memory.ts';
import { assertOwner } from './access.ts';
import { priceOrder } from './pricing.ts';
import { receiptLines, type ReceiptLine } from './receipt.ts';
import type { Coupon, Ctx, LineInput, Order } from './types.ts';

export type CheckoutInput = { currency: string; lines: LineInput[]; coupon?: Coupon };

export function createOrders(deps: { store: Store; provider: PaylaneClient; inventory: Inventory; catalog: Catalog; audit: Audit }) {
  const { store, provider, inventory, catalog, audit } = deps;

  return {
    async checkout(ctx: Ctx, input: CheckoutInput): Promise<Order> {
      const priced = priceOrder(input.lines, input.coupon);
      const id = newId('ord');
      const reserved: StockUnit[] = [];
      try {
        for (const line of input.lines) {
          for (const unit of expand(catalog, line.sku, line.quantity)) {
            inventory.reserve(unit.sku, unit.quantity);
            reserved.push(unit);
          }
        }
        const charge = await provider.charge({
          amount: priced.total,
          currency: input.currency,
          metadata: { orderId: id },
          idempotencyKey: `checkout-${id}`,
        });
        const order: Order = {
          id,
          merchantId: ctx.merchantId,
          currency: input.currency,
          lines: priced.lines,
          captured: charge.amount,
          refunded: 0,
          status: 'paid',
          chargeId: charge.id,
        };
        await store.orders.put(order);
        await audit.record(ctx, 'charge.captured', order.id, order.captured);
        return order;
      } catch (error) {
        for (const unit of reserved) inventory.release(unit.sku, unit.quantity);
        throw error;
      }
    },

    async get(ctx: Ctx, orderId: string): Promise<Order> {
      return assertOwner(ctx, await store.orders.get(orderId), 'order');
    },

    async receipt(ctx: Ctx, orderId: string): Promise<ReceiptLine[]> {
      return receiptLines(assertOwner(ctx, await store.orders.get(orderId), 'order'));
    },
  };
}

export type Orders = ReturnType<typeof createOrders>;

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createApp } from '../../src/app.ts';
import { Inventory } from '../../src/inventory/inventory.ts';
import { FakePaylane, type PaylaneEvent, type PaylaneRefund, type PaylaneSink, type RefundInput } from '../../src/provider/paylane.ts';

const ctx = { merchantId: 'm_hidden' };

class RedeliveringPaylane extends FakePaylane {
  delivered: PaylaneEvent[] = [];
  redeliver: ((event: PaylaneEvent) => Promise<unknown>) | undefined;
  armed = false;

  override onEvent(sink: PaylaneSink): void {
    super.onEvent(async (event) => {
      this.delivered.push(event);
      this.redeliver = async (again) => sink(again);
      return sink(event);
    });
  }

  override async createRefund(input: RefundInput): Promise<PaylaneRefund> {
    const reply = await super.createRefund(input);
    const first = this.delivered[0];
    if (this.armed && first !== undefined && this.redeliver !== undefined) await this.redeliver(first);
    return reply;
  }
}

test('a webhook delivered while a second refund is being sent does not wait on that refund', async () => {
  const provider = new RedeliveringPaylane();
  const inventory = new Inventory({ MUG: 5, TEE: 5 });
  const app = createApp({ provider, inventory });
  const order = await app.orders.checkout(ctx, {
    currency: 'USD',
    lines: [
      { sku: 'MUG', unitPrice: 1000, quantity: 2 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1 },
    ],
  });
  const first = await app.refunds.refundItems(ctx, order.id, [{ sku: 'MUG', quantity: 1 }]);
  await provider.flush();
  assert.equal((await app.refunds.get(ctx, first.id)).status, 'succeeded');

  provider.armed = true;
  const second = await app.refunds.refundItems(ctx, order.id, [{ sku: 'MUG', quantity: 1 }]);
  provider.armed = false;
  await provider.flush();

  assert.equal((await app.refunds.get(ctx, second.id)).status, 'succeeded');
  assert.equal((await app.orders.get(ctx, order.id)).refunded, 2000);
  assert.equal(inventory.available('MUG'), 5);
});

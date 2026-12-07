import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createAudit } from '../src/audit/audit.ts';
import type { Catalog } from '../src/catalog/catalog.ts';
import { AccessError } from '../src/errors.ts';
import { Inventory, InventoryError } from '../src/inventory/inventory.ts';
import { createOrders } from '../src/orders/orders.ts';
import { FakePaylane } from '../src/provider/paylane.ts';
import { createStore } from '../src/store/memory.ts';

const ctx = { merchantId: 'm_1' };

function setup(stock: Record<string, number>, catalog: Catalog = {}) {
  const inventory = new Inventory(stock);
  const store = createStore();
  const orders = createOrders({ store, provider: new FakePaylane(), inventory, catalog, audit: createAudit(store.audit) });
  return { orders, inventory, store };
}

test('checkout reserves stock and captures the priced total', async () => {
  const { orders, inventory } = setup({ MUG: 5 });
  const order = await orders.checkout(ctx, { currency: 'USD', lines: [{ sku: 'MUG', unitPrice: 1200, quantity: 2 }] });
  assert.equal(order.captured, 2400);
  assert.equal(order.status, 'paid');
  assert.equal(inventory.available('MUG'), 3);
});

test('checkout releases reserved stock when a later line is short', async () => {
  const { orders, inventory } = setup({ MUG: 5, TEE: 0 });
  await assert.rejects(
    orders.checkout(ctx, {
      currency: 'USD',
      lines: [
        { sku: 'MUG', unitPrice: 1200, quantity: 2 },
        { sku: 'TEE', unitPrice: 2500, quantity: 1 },
      ],
    }),
    InventoryError,
  );
  assert.equal(inventory.available('MUG'), 5);
});

test('orders are visible only to their merchant', async () => {
  const { orders } = setup({ MUG: 5 });
  const order = await orders.checkout(ctx, { currency: 'USD', lines: [{ sku: 'MUG', unitPrice: 1200, quantity: 1 }] });
  assert.equal((await orders.get(ctx, order.id)).id, order.id);
  await assert.rejects(orders.get({ merchantId: 'm_2' }, order.id), AccessError);
});

test('checkout reserves the components of a bundle', async () => {
  const { orders, inventory } = setup({ MUG: 5, TEE: 5 }, { GIFTSET: { MUG: 1, TEE: 2 } });
  await orders.checkout(ctx, { currency: 'USD', lines: [{ sku: 'GIFTSET', unitPrice: 3000, quantity: 2 }] });
  assert.equal(inventory.available('MUG'), 3);
  assert.equal(inventory.available('TEE'), 1);
});

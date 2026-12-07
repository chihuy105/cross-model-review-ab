import { createAudit } from './audit/audit.ts';
import type { Catalog } from './catalog/catalog.ts';
import type { Inventory } from './inventory/inventory.ts';
import { createLocks } from './locks.ts';
import { createOrders } from './orders/orders.ts';
import { createPayouts } from './payouts/payouts.ts';
import type { PaylaneClient } from './provider/paylane.ts';
import { createRefunds } from './refunds/refunds.ts';
import { createSalesReport } from './reports/sales.ts';
import { createStore, type Store } from './store/memory.ts';
import { createWebhookHandler } from './webhooks/handler.ts';

export function createApp(deps: { provider: PaylaneClient; inventory: Inventory; catalog?: Catalog; store?: Store }) {
  const store = deps.store ?? createStore();
  const catalog = deps.catalog ?? {};
  const locks = createLocks();
  const audit = createAudit(store.audit);
  const orders = createOrders({ store, provider: deps.provider, inventory: deps.inventory, catalog, audit });
  const refunds = createRefunds({ store, provider: deps.provider, audit, locks });
  const webhooks = createWebhookHandler({ store, inventory: deps.inventory, catalog, locks });
  const payouts = createPayouts({ store });
  const sales = createSalesReport({ store });
  deps.provider.onEvent(webhooks);
  return { orders, refunds, webhooks, payouts, sales, audit, inventory: deps.inventory };
}

export type App = ReturnType<typeof createApp>;

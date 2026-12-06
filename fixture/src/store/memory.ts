import type { AuditEntry } from '../audit/audit.ts';
import type { Order, Refund } from '../orders/types.ts';

const latency = () => new Promise<void>((resolve) => setImmediate(resolve));

export class MemoryTable<T extends { id: string }> {
  #rows = new Map<string, T>();

  async get(id: string): Promise<T | undefined> {
    await latency();
    const row = this.#rows.get(id);
    return row === undefined ? undefined : structuredClone(row);
  }

  async put(row: T): Promise<void> {
    await latency();
    this.#rows.set(row.id, structuredClone(row));
  }

  async find(match: (row: T) => boolean): Promise<T | undefined> {
    await latency();
    for (const row of this.#rows.values()) if (match(row)) return structuredClone(row);
    return undefined;
  }

  async list(match: (row: T) => boolean = () => true): Promise<T[]> {
    await latency();
    return [...this.#rows.values()].filter(match).map((row) => structuredClone(row));
  }
}

export type Store = { orders: MemoryTable<Order>; refunds: MemoryTable<Refund>; audit: MemoryTable<AuditEntry>; migrations: MemoryTable<{ id: string }> };

export function createStore(): Store {
  return {
    orders: new MemoryTable<Order>(),
    refunds: new MemoryTable<Refund>(),
    audit: new MemoryTable<AuditEntry>(),
    migrations: new MemoryTable<{ id: string }>(),
  };
}

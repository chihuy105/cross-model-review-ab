export class InventoryError extends Error {
  name = 'InventoryError';
}

export class Inventory {
  #stock = new Map<string, number>();

  constructor(initial: Record<string, number> = {}) {
    for (const [sku, quantity] of Object.entries(initial)) this.#stock.set(sku, quantity);
  }

  available(sku: string): number {
    return this.#stock.get(sku) ?? 0;
  }

  reserve(sku: string, quantity: number): void {
    const left = this.available(sku);
    if (quantity > left) throw new InventoryError(`only ${left} of ${sku} left`);
    this.#stock.set(sku, left - quantity);
  }

  release(sku: string, quantity: number): void {
    this.#stock.set(sku, this.available(sku) + quantity);
  }
}

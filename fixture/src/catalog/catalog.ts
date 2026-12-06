export type Catalog = Record<string, Record<string, number>>;

export type StockUnit = { sku: string; quantity: number };

export function expand(catalog: Catalog, sku: string, quantity: number): StockUnit[] {
  const parts = catalog[sku];
  if (parts === undefined) return [{ sku, quantity }];
  return Object.entries(parts).map(([part, perBundle]) => ({ sku: part, quantity: perBundle * quantity }));
}

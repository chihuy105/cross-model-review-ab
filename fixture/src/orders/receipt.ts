import type { Order, PricedLine } from './types.ts';

export type ReceiptLine = { sku: string; quantity: number; unitPrice: number; total: number };

export function unitPrice(line: PricedLine): number {
  return Math.round(line.net / line.quantity);
}

export function receiptLines(order: Order): ReceiptLine[] {
  return order.lines.map((line) => ({ sku: line.sku, quantity: line.quantity, unitPrice: unitPrice(line), total: line.net }));
}

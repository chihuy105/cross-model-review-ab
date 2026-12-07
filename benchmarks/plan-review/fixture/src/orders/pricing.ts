import { allocate } from '../money/allocate.ts';
import type { Coupon, LineInput, PricedLine } from './types.ts';

export function priceOrder(lines: LineInput[], coupon?: Coupon): { lines: PricedLine[]; total: number } {
  if (lines.length === 0) throw new RangeError('an order needs at least one line');
  if (new Set(lines.map((line) => line.sku)).size !== lines.length) throw new RangeError('each sku may appear on one line only');
  const gross = lines.map((line) => line.unitPrice * line.quantity);
  const grossTotal = gross.reduce((acc, value) => acc + value, 0);
  const discountTotal = coupon ? Math.round((grossTotal * coupon.percentOff) / 100) : 0;
  const discounts = discountTotal > 0 ? allocate(discountTotal, gross) : gross.map(() => 0);
  const priced = lines.map((line, index) => ({
    ...line,
    gross: gross[index],
    discount: discounts[index],
    net: gross[index] - discounts[index],
  }));
  return { lines: priced, total: priced.reduce((acc, line) => acc + line.net, 0) };
}

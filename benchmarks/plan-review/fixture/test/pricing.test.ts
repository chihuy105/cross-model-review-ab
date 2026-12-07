import { test } from 'node:test';
import assert from 'node:assert/strict';
import { priceOrder } from '../src/orders/pricing.ts';

test('priceOrder spreads a coupon over lines by their gross', () => {
  const priced = priceOrder(
    [
      { sku: 'MUG', unitPrice: 1200, quantity: 2 },
      { sku: 'TEE', unitPrice: 2500, quantity: 1 },
    ],
    { percentOff: 10 },
  );
  assert.deepEqual(priced.lines.map((line) => line.discount), [240, 250]);
  assert.deepEqual(priced.lines.map((line) => line.net), [2160, 2250]);
  assert.equal(priced.total, 4410);
});

test('priceOrder without a coupon charges the gross', () => {
  const priced = priceOrder([{ sku: 'MUG', unitPrice: 999, quantity: 3 }]);
  assert.equal(priced.total, 2997);
  assert.equal(priced.lines[0].discount, 0);
});

test('priceOrder rejects empty orders and repeated skus', () => {
  assert.throws(() => priceOrder([]), RangeError);
  assert.throws(
    () =>
      priceOrder([
        { sku: 'MUG', unitPrice: 100, quantity: 1 },
        { sku: 'MUG', unitPrice: 100, quantity: 2 },
      ]),
    RangeError,
  );
});

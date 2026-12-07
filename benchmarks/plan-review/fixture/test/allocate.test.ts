import { test } from 'node:test';
import assert from 'node:assert/strict';
import { allocate } from '../src/money/allocate.ts';

test('allocate keeps every unit of the total', () => {
  const parts = allocate(1001, [5, 3, 2]);
  assert.deepEqual(parts, [501, 300, 200]);
  assert.equal(parts.reduce((acc, part) => acc + part, 0), 1001);
});

test('allocate follows the weights', () => {
  assert.deepEqual(allocate(100, [3, 1]), [75, 25]);
  assert.deepEqual(allocate(0, [2, 5]), [0, 0]);
});

test('allocate rejects weights with nothing to split by', () => {
  assert.throws(() => allocate(10, []), RangeError);
  assert.throws(() => allocate(10, [0, 0]), RangeError);
});

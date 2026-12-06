import { AccessError } from '../errors.ts';
import type { Ctx } from './types.ts';

export function assertOwner<T extends { merchantId: string }>(ctx: Ctx, record: T | undefined, label: string): T {
  if (record === undefined || record.merchantId !== ctx.merchantId) throw new AccessError(`${label} not found`);
  return record;
}

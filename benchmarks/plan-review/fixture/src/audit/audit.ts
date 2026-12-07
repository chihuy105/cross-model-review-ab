import { newId } from '../ids.ts';
import type { Ctx } from '../orders/types.ts';
import type { MemoryTable } from '../store/memory.ts';

export type AuditEntry = { id: string; merchantId: string; action: string; subjectId: string; amount: number };

export function createAudit(table: MemoryTable<AuditEntry>) {
  return {
    async record(ctx: Ctx, action: string, subjectId: string, amount: number): Promise<void> {
      await table.put({ id: newId('aud'), merchantId: ctx.merchantId, action, subjectId, amount });
    },

    async list(ctx: Ctx): Promise<AuditEntry[]> {
      return table.list((entry) => entry.merchantId === ctx.merchantId);
    },
  };
}

export type Audit = ReturnType<typeof createAudit>;

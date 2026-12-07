import { randomUUID } from 'node:crypto';

export type PaylaneMetadata = Record<string, string>;

export type PaylaneEvent = {
  id: string;
  type: 'refund.succeeded' | 'refund.failed';
  data: { id: string; chargeId: string; amount: number; metadata: PaylaneMetadata };
};

export type PaylaneCharge = { id: string; status: 'captured'; amount: number };

export type PaylaneRefund = { id: string; status: 'pending'; amount: number };

export type ChargeInput = { amount: number; currency: string; metadata?: PaylaneMetadata; idempotencyKey?: string };

export type RefundInput = { chargeId: string; amount: number; metadata?: PaylaneMetadata; idempotencyKey?: string };

export type PaylaneSink = (event: PaylaneEvent) => unknown;

export interface PaylaneClient {
  charge(input: ChargeInput): Promise<PaylaneCharge>;
  createRefund(input: RefundInput): Promise<PaylaneRefund>;
  onEvent(sink: PaylaneSink): void;
}

export class PaylaneError extends Error {
  name = 'PaylaneError';
}

const latency = () => new Promise<void>((resolve) => setImmediate(resolve));

const token = () => randomUUID().replaceAll('-', '').slice(0, 14);

export class FakePaylane implements PaylaneClient {
  #charges = new Map<string, { id: string; amount: number; refunded: number }>();
  #replies = new Map<string, PaylaneCharge | PaylaneRefund>();
  #outbox: PaylaneEvent[] = [];
  #sink: PaylaneSink | undefined;
  #failNext = false;

  onEvent(sink: PaylaneSink): void {
    this.#sink = sink;
  }

  failNext(): void {
    this.#failNext = true;
  }

  async charge(input: ChargeInput): Promise<PaylaneCharge> {
    await latency();
    const replay = input.idempotencyKey ? this.#replies.get(input.idempotencyKey) : undefined;
    if (replay) return { ...(replay as PaylaneCharge) };
    if (!Number.isSafeInteger(input.amount) || input.amount <= 0) throw new PaylaneError(`invalid amount ${input.amount}`);
    const charge = { id: `ch_${token()}`, amount: input.amount, refunded: 0 };
    this.#charges.set(charge.id, charge);
    const reply: PaylaneCharge = { id: charge.id, status: 'captured', amount: charge.amount };
    if (input.idempotencyKey) this.#replies.set(input.idempotencyKey, reply);
    return { ...reply };
  }

  async createRefund(input: RefundInput): Promise<PaylaneRefund> {
    await latency();
    const replay = input.idempotencyKey ? this.#replies.get(input.idempotencyKey) : undefined;
    if (replay) return { ...(replay as PaylaneRefund) };
    const charge = this.#charges.get(input.chargeId);
    if (!charge) throw new PaylaneError(`no such charge ${input.chargeId}`);
    if (!Number.isSafeInteger(input.amount) || input.amount <= 0) throw new PaylaneError(`invalid amount ${input.amount}`);
    const remaining = charge.amount - charge.refunded;
    if (input.amount > remaining) throw new PaylaneError(`refund of ${input.amount} exceeds the ${remaining} left on ${charge.id}`);
    const failed = this.#failNext;
    this.#failNext = false;
    if (!failed) charge.refunded += input.amount;
    const reply: PaylaneRefund = { id: `re_${token()}`, status: 'pending', amount: input.amount };
    if (input.idempotencyKey) this.#replies.set(input.idempotencyKey, reply);
    this.#outbox.push({
      id: `evt_${token()}`,
      type: failed ? 'refund.failed' : 'refund.succeeded',
      data: { id: reply.id, chargeId: charge.id, amount: input.amount, metadata: { ...(input.metadata ?? {}) } },
    });
    return { ...reply };
  }

  async flush(): Promise<void> {
    const due = this.#outbox.splice(0);
    const retry: PaylaneEvent[] = [];
    for (const event of due) {
      try {
        await this.#sink?.(event);
      } catch {
        retry.push(event);
      }
    }
    this.#outbox.unshift(...retry);
  }
}

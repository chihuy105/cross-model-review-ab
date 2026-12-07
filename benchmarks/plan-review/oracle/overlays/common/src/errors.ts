export type RefundErrorCode = 'ALREADY_REFUNDED' | 'NOT_REFUNDABLE' | 'QUANTITY_EXCEEDED';

export class RefundError extends Error {
  readonly code: RefundErrorCode;

  constructor(code: RefundErrorCode, message: string) {
    super(message);
    this.name = 'RefundError';
    this.code = code;
  }
}

export class AccessError extends Error {
  name = 'AccessError';
}

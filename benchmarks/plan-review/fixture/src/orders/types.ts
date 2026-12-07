export type Ctx = { merchantId: string };

export type LineInput = { sku: string; unitPrice: number; quantity: number };

export type Coupon = { percentOff: number };

export type PricedLine = LineInput & { gross: number; discount: number; net: number };

export type OrderStatus = 'paid' | 'refunded';

export type Order = {
  id: string;
  merchantId: string;
  currency: string;
  lines: PricedLine[];
  captured: number;
  refunded: number;
  status: OrderStatus;
  chargeId: string;
};

export type RefundStatus = 'pending' | 'succeeded' | 'failed';

export type Refund = {
  id: string;
  orderId: string;
  merchantId: string;
  amount: number;
  status: RefundStatus;
  providerRefundId: string;
};

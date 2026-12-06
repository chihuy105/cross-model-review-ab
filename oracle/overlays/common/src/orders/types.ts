export type Ctx = { merchantId: string };

export type LineInput = { sku: string; unitPrice: number; quantity: number };

export type Coupon = { percentOff: number };

export type PricedLine = LineInput & { gross: number; discount: number; net: number };

export type OrderStatus = 'paid' | 'partially_refunded' | 'refunded';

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

export type RefundItem = { sku: string; quantity: number };

export type Refund = {
  id: string;
  orderId: string;
  merchantId: string;
  amount: number;
  items: RefundItem[];
  status: RefundStatus;
  providerRefundId: string;
};

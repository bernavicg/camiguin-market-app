const PRODUCT_ALLOWED = {
  draft: ['active'],
  active: ['draft', 'archived'],
  archived: ['draft'],
};

const ORDER_ALLOWED = {
  pending: ['confirmed', 'cancelled'],
  confirmed: ['shipped', 'cancelled'],
  shipped: ['delivered'],
  delivered: [],
  cancelled: [],
};

/**
 * Returns 'ok', 'invalid_status', 'store_not_approved' or 'invalid_transition'.
 * `from === to` is a no-op and is allowed.
 */
export function canProductStatus(from, to, { storeApproved }) {
  if (!Object.hasOwn(PRODUCT_ALLOWED, from) || !Object.hasOwn(PRODUCT_ALLOWED, to)) return 'invalid_status';
  if (from === to) return 'ok';
  if (to === 'active' && !storeApproved) return 'store_not_approved';
  return PRODUCT_ALLOWED[from].includes(to) ? 'ok' : 'invalid_transition';
}

/** Returns 'ok', 'invalid_status' or 'invalid_transition'. `from === to` is a no-op. */
export function canOrderStatus(from, to) {
  if (!Object.hasOwn(ORDER_ALLOWED, from) || !Object.hasOwn(ORDER_ALLOWED, to)) return 'invalid_status';
  if (from === to) return 'ok';
  return ORDER_ALLOWED[from].includes(to) ? 'ok' : 'invalid_transition';
}

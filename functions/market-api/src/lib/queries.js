import { Query } from 'node-appwrite';

export function activeProductsOf(storeId) {
  return [
    Query.equal('storeId', storeId),
    Query.equal('status', 'active'),
    Query.orderAsc('$id'),
  ];
}

export function ordersByBuyer(buyerId) {
  return [Query.equal('buyerId', buyerId), Query.orderDesc('$id')];
}

export function ordersByStore(storeId) {
  return [Query.equal('storeId', storeId), Query.orderDesc('$id')];
}

export function ordersByStatus(status) {
  return [Query.equal('status', status), Query.orderDesc('$id')];
}

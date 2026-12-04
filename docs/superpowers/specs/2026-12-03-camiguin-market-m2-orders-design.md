# Camiguin Online Market — M2 Orders Backend Design

**Status:** Proposal (not yet implemented). For review before M2 work begins.

**Depends on:** M1 (schema, market-api, roles, permission model, 12-test suite).

---

## 1. Goal

Turn the M1 catalog into a working marketplace: a buyer can place an order
against one or more products from one store, stock is decremented safely,
the seller fulfills it, and the buyer can track it. Cash-on-delivery only
for M2; payments are deferred to M3.

## 2. Scope (in / out)

**In:**
- `orders` and `order_items` collections.
- Create order from cart (validates stock, snapshots prices, decrements stock).
- Order status machine (pending → confirmed → shipped → delivered; cancel).
- Buyer order history; seller fulfillment queue; admin oversight.
- Stock restoration on cancel; low-stock visibility.
- Permission + pagination tests (M2 suite, mirroring M1).

**Out (deferred):**
- Payments (M3).
- Delivery routing / rider assignment (M3, FreeRoute).
- Reviews (M3).
- Messaging (M3).

## 3. Data model

### `orders` (documentSecurity: true, $permissions: [])
| field | type | notes |
|---|---|---|
| buyerId | string(36) req | user.sub |
| storeId | string(36) req | |
| status | enum req | pending, confirmed, shipped, delivered, cancelled |
| subtotalCentavos | integer req | sum of line totals at order time |
| deliveryFeeCentavos | integer | 0 in M2 (COD, flat) |
| totalCentavos | integer req | |
| deliveryAddress | string(300) | buyer text address |
| municipality | enum | Camiguin municipalities |
| notes | string(500) | buyer note to seller |
| cancelledReason | string(200) | |
| reviewedBy | string(36) | admin/seller actor |
| reviewedAt | datetime | |
| createdAt, updatedAt | datetime | |

Indexes: `idx_buyerId` (key), `idx_storeId` (key), `idx_status` (key),
`idx_storeId_status` (key: storeId, status).

### `order_items` (documentSecurity: true, $permissions: [])
| field | type | notes |
|---|---|---|
| orderId | string(36) req | |
| productId | string(36) req | |
| storeId | string(36) req | denormalized for seller queries |
| name | string(100) req | snapshot |
| unit | enum req | snapshot |
| priceCentavos | integer req | snapshot at order time |
| quantity | integer req min 1 | |
| lineTotalCentavos | integer req | price * quantity |

Indexes: `idx_orderId` (key), `idx_productId` (key).

## 4. Actions (market-api)

Buyer:
- `order.create` — `{ storeId, items: [{productId, quantity}], deliveryAddress?, municipality?, notes? }`
  - Validates: store approved & not suspended, products active & in stock, quantities ≤ stock, all items same store.
  - Snapshots name/unit/price, computes totals.
  - Decrements stock per product; on any failure rolls back already-decremented stock.
  - Creates order (status pending) + order_items.
  - Returns `{ orderId, totalCentavos }`.
- `order.listMine` — buyer's orders, paginated by `$id`.
- `order.get` — buyer (own), seller (own store), admin.

Seller:
- `order.listForStore` — store's orders, paginated.
- `order.confirm` — pending → confirmed.
- `order.ship` — confirmed → shipped.
- `order.deliver` — shipped → delivered (or seller marks delivered).
- `order.cancel` — seller cancels (restocks) with reason.

Admin:
- `order.listAll` — paginated, optional status filter.
- `order.cancel` (admin) — any non-delivered order, restocks.

Transitions enforced in `transitions.js` (reuse M1 pattern).

## 5. Stock safety

Appwrite has no cross-document transactions. Strategy:
1. Read all products; verify stock ≥ requested for each.
2. Decrement each product's stock (sequential writes).
3. On any failure mid-way, re-increment the ones already decremented (best-effort rollback) and abort with `insufficient_stock` / `internal_error`.
4. Order + items created only after all decrements succeed.
5. Cancel restores stock (increment).

Acceptable for "gamay ra" volume; document the limitation. Revisit with a queue/worker if needed.

## 6. Permissions

- `orders`, `order_items`: documentSecurity true, $permissions [] (server-only writes).
- Reads via market-api only (no direct client reads), except buyer may read own order via server action. Keeps M1 "writes through function" rule consistent.
- Roles via labels: buyer/seller/admin, same as M1.

## 7. Indexes & pagination

- All list actions use `listAll`-style paging by `$id`, 100/page, mirroring M1 test 12 pattern.
- M2 test: create >100 orders for one store, cancel, assert all restored; suspend store mid-flow assertions.

## 8. Tests (M2 suite)

Mirror M1 tests 1–12:
1. buyer can create order from in-stock products.
2. order.create rejects mixed-store items.
3. order.create rejects insufficient stock (no partial decrement).
4. order.create rejects archived/inactive products.
5. seller cannot create order for another store's product.
6. buyer sees only own orders.
7. seller sees only own store's orders.
8. admin sees all.
9. status transitions enforced (invalid transition rejected).
10. cancel restores stock.
11. delivered order cannot be cancelled.
12. pagination: >100 orders for one store, cancel all, assert stock restored and none stuck.

## 9. Android impact (later)

- Cart screen, checkout, order history, seller fulfillment screen.
- Out of M2 backend scope; Android work starts after M2 backend tests pass.

## 10. Open questions

- Should a buyer be able to order from multiple stores in one checkout (split orders)? Proposal: no for M2 — one store per order; cart groups by store.
- Delivery fee flat 0 for M2 (COD). Revisit in M3.
- Should stock decrement happen at create or at confirm? Proposal: at create (reserve), cancel restores. Simpler and prevents oversell.

---

**Next step if approved:** write `appwrite.config.json` additions (orders, order_items), add actions + transitions + tests, run M2 suite. Reply "go" to start, or list changes.

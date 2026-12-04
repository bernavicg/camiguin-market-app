import { Client, Databases, Users } from 'node-appwrite';
import { ID, Query } from 'node-appwrite';
import { ApiError, badRequest, conflict, forbidden, notFound } from './lib/errors.js';
import { resolveCaller } from './lib/caller.js';
import { validate } from './lib/validate.js';
import { listAll } from './lib/list-all.js';
import { activeProductsOf, ordersByBuyer, ordersByStore, ordersByStatus } from './lib/queries.js';
import { privateDoc, publicDoc } from './lib/permissions.js';
import { canProductStatus, canOrderStatus } from './lib/transitions.js';

const DATABASE = 'market';
const send = (res, payload, status) => res.json(payload, status);

// Stripe configuration – requires STRIPE_SECRET_KEY in the function environment
const stripe = require('stripe')(process.env.STRIPE_SECRET_KEY || 'sk_test_default');

// Helper functions (module-level, not cached separately)
const isAdmin = (caller) => caller.labels.includes('admin');
const findOne = async (databases, collection, queries) => {
  const result = await databases.listDocuments(DATABASE, collection, queries);
  return result.documents[0] ?? null;
};
const fetchOne = async (databases, collection, id, what) => {
  try { return await databases.getDocument(DATABASE, collection, id); }
  catch (err) { if (err?.code === 404) notFound(what); throw err; }
};
const assertProfile = async (databases, caller) => {
  const profile = await findOne(databases, 'profiles', [Query.equal('userId', caller.id), Query.limit(1)]);
  if (!profile) conflict('profile_required');
  return profile;
};
const assertSeller = (caller) => { if (!caller.labels.includes('seller')) forbidden('seller_required'); };
const assertStoreOwner = (caller, store) => { if (store.ownerId !== caller.id) forbidden('store_owner_required'); };
const rewriteProductPermissions = async (databases, store, permissions) => {
  const products = await listAll(databases, DATABASE, 'products', activeProductsOf(store.$id));
  for (const product of products) {
    await databases.updateDocument(DATABASE, 'products', product.$id, { status: product.status }, permissions);
  }
  return products.length;
};
const isDuplicateKeyError = (err) => err?.code === 409 || err?.type === 'document_already_exists';
// The pre-check is a single lookup; the unique index is the real guard, so a
// concurrent submit that loses the race is handled on its duplicate-key error.
const findExistingOrder = async (databases, buyerId, idempotencyKey) =>
  findOne(databases, 'orders', [Query.equal('buyerId', buyerId), Query.equal('idempotencyKey', idempotencyKey), Query.limit(1)]);
// A losing duplicate-key submit must return the winner's order. Reads are strongly
// consistent, but retry briefly so a just-committed order is never missed.
const waitForExistingOrder = async (databases, buyerId, idempotencyKey) => {
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const existing = await findExistingOrder(databases, buyerId, idempotencyKey);
    if (existing) return existing;
    if (attempt < 2) await new Promise((resolve) => setTimeout(resolve, 25 * (attempt + 1)));
  }
  return null;
};

export default async ({ req, res, log, error }) => {
  const endpoint = process.env.APPWRITE_FUNCTION_API_ENDPOINT ?? process.env.APPWRITE_ENDPOINT;
  const projectId = process.env.APPWRITE_FUNCTION_PROJECT_ID ?? process.env.APPWRITE_PROJECT_ID;
  const apiKey = process.env.APPWRITE_API_KEY || req.headers?.['x-appwrite-key'];
  if (!endpoint || !projectId || !apiKey) {
    error('market-api: missing endpoint, project ID or dynamic API key');
    return send(res, { ok: false, error: { code: 500, message: 'misconfigured' } }, 500);
  }
  let payload;
  try { payload = typeof req.body === 'string' ? JSON.parse(req.body) : (req.body ?? {}); }
  catch { return send(res, { ok: false, error: { code: 400, message: 'invalid_json' } }, 400); }
  const action = payload?.action;
  const data = payload?.data ?? {};
  const caller = await resolveCaller({ headers: req.headers ?? {}, endpoint, projectId, log });
  if (!caller) return send(res, { ok: false, error: { code: 401, message: 'unauthenticated' } }, 401);
  const client = new Client().setEndpoint(endpoint).setProject(projectId).setKey(apiKey);
  const databases = new Databases(client);
  const users = new Users(client);

  if (typeof action !== 'string') {
    return send(res, { ok: false, error: { code: 400, message: 'unknown_action' } }, 400);
  }

  try {
  if (action === 'order.confirm') {
    const { orderId } = data;
    const order = await databases.getDocument(DATABASE, 'orders', orderId);
    const store = await databases.getDocument(DATABASE, 'stores', order.storeId);
    if (store.ownerId !== caller.id && !caller.labels.includes('admin')) forbidden('store_owner_required');
    const verdict = canOrderStatus(order.status, 'confirmed');
    if (verdict !== 'ok') return send(res, { ok: false, error: { code: 400, message: verdict } }, 400);
    const upd = await databases.updateDocument(DATABASE, 'orders', orderId, { status: 'confirmed' });
    return send(res, { ok: true, data: upd }, 200);
  }

  if (action === 'order.ship') {
    const { orderId } = data;
    const order = await databases.getDocument(DATABASE, 'orders', orderId);
    const store = await databases.getDocument(DATABASE, 'stores', order.storeId);
    if (store.ownerId !== caller.id && !caller.labels.includes('admin')) forbidden('store_owner_required');
    const verdict = canOrderStatus(order.status, 'shipped');
    if (verdict !== 'ok') return send(res, { ok: false, error: { code: 400, message: verdict } }, 400);
    const upd = await databases.updateDocument(DATABASE, 'orders', orderId, { status: 'shipped' });
    return send(res, { ok: true, data: upd }, 200);
  }

  if (action === 'order.deliver') {
    const { orderId } = data;
    const order = await databases.getDocument(DATABASE, 'orders', orderId);
    const store = await databases.getDocument(DATABASE, 'stores', order.storeId);
    if (store.ownerId !== caller.id && !caller.labels.includes('admin')) forbidden('store_owner_required');
    const verdict = canOrderStatus(order.status, 'delivered');
    if (verdict !== 'ok') return send(res, { ok: false, error: { code: 400, message: verdict } }, 400);
    const upd = await databases.updateDocument(DATABASE, 'orders', orderId, { status: 'delivered' });
    return send(res, { ok: true, data: upd }, 200);
  }

  if (action === 'order.get') {
    const { orderId } = data;
    const order = await databases.getDocument(DATABASE, 'orders', orderId);
    const store = await databases.getDocument(DATABASE, 'stores', order.storeId);
    const isBuyer = order.buyerId === caller.id;
    const isSeller = store.ownerId === caller.id;
    const isAdminUser = caller.labels.includes('admin');
    if (!isBuyer && !isSeller && !isAdminUser) forbidden('order_access_denied');
    const items = await databases.listDocuments(DATABASE, 'order_items', [Query.equal('orderId', orderId), Query.limit(100)]);
    return send(res, { ok: true, data: { ...order, items: items.documents } }, 200);
  }

  if (action === 'order.cancel') {
    const { orderId, reason } = data;
    const order = await databases.getDocument(DATABASE, 'orders', orderId);
    const store = await databases.getDocument(DATABASE, 'stores', order.storeId);
    const isBuyer = order.buyerId === caller.id;
    const isSeller = store.ownerId === caller.id;
    const isAdminUser = caller.labels.includes('admin');
    if (!isBuyer && !isSeller && !isAdminUser) forbidden('order_access_denied');
    const verdict = canOrderStatus(order.status, 'cancelled');
    if (verdict !== 'ok') return send(res, { ok: false, error: { code: 400, message: verdict } }, 400);
    if (isBuyer && !isSeller && !isAdminUser && order.status !== 'pending') forbidden('buyer_cannot_cancel');
    const items = await databases.listDocuments(DATABASE, 'order_items', [Query.equal('orderId', orderId), Query.limit(100)]);
    for (const item of items.documents) {
      try { await databases.incrementDocumentAttribute(DATABASE, 'products', item.productId, 'stock', item.quantity); } catch { }
    }
    const update = { status: 'cancelled' };
    if (reason) update.cancelledReason = reason;
    update.reviewedBy = caller.id;
    update.reviewedAt = new Date().toISOString();
    const upd = await databases.updateDocument(DATABASE, 'orders', orderId, update);
    return send(res, { ok: true, data: upd }, 200);
  }

    let result;
    switch (action) {
      case 'profile.upsert': {
        const existing = await findOne(databases, 'profiles', [Query.equal('userId', caller.id), Query.limit(1)]);
        const fields = validate('profile.upsert', data, { partial: Boolean(existing) });
        if (existing) {
          result = await databases.updateDocument(DATABASE, 'profiles', existing.$id, fields, privateDoc(caller.id));
        } else {
          result = await databases.createDocument(DATABASE, 'profiles', ID.unique(), { ...fields, userId: caller.id }, privateDoc(caller.id));
          if (!caller.labels.some((label) => ['buyer', 'seller', 'admin'].includes(label))) {
            await users.updateLabels(caller.id, [...caller.labels, 'buyer']);
            log?.(`profile.upsert: labelled ${caller.id} as buyer`);
          }
        }
        break;
      }
      case 'store.create': {
        assertSeller(caller); await assertProfile(databases, caller);
        const fields = validate('store.create', data);
        const own = await findOne(databases, 'stores', [Query.equal('ownerId', caller.id), Query.limit(1)]);
        if (own) conflict('store_already_exists');
        const taken = await findOne(databases, 'stores', [Query.equal('slug', fields.slug), Query.limit(1)]);
        if (taken) conflict('slug_taken');
        result = await databases.createDocument(DATABASE, 'stores', ID.unique(), { ...fields, ownerId: caller.id, status: 'pending' }, privateDoc(caller.id));
        break;
      }
      case 'store.update': {
        const { storeId, ...fields } = validate('store.update', data, { partial: true });
        const store = await fetchOne(databases, 'stores', storeId, 'store');
        assertStoreOwner(caller, store);
        result = await databases.updateDocument(DATABASE, 'stores', store.$id, fields, privateDoc(store.ownerId));
        break;
      }
      case 'product.create': {
        assertSeller(caller); await assertProfile(databases, caller);
        const fields = validate('product.create', data);
        const store = await fetchOne(databases, 'stores', fields.storeId, 'store');
        assertStoreOwner(caller, store);
        if (store.status !== 'approved') conflict('store_not_approved');
        await fetchOne(databases, 'categories', fields.categoryId, 'category');
        result = await databases.createDocument(DATABASE, 'products', ID.unique(), { ...fields, status: 'draft' }, privateDoc(caller.id));
        break;
      }
      case 'product.update': {
        const { productId, ...fields } = validate('product.update', data, { partial: true });
        const product = await fetchOne(databases, 'products', productId, 'product');
        const store = await fetchOne(databases, 'stores', product.storeId, 'store');
        assertStoreOwner(caller, store);
        if (fields.categoryId) await fetchOne(databases, 'categories', fields.categoryId, 'category');
        const permissions = product.status === 'active' ? publicDoc(store.ownerId) : privateDoc(store.ownerId);
        result = await databases.updateDocument(DATABASE, 'products', product.$id, fields, permissions);
        break;
      }
      case 'product.setStatus': {
        const { productId, status } = validate('product.setStatus', data);
        const product = await fetchOne(databases, 'products', productId, 'product');
        const store = await fetchOne(databases, 'stores', product.storeId, 'store');
        assertStoreOwner(caller, store);
        const verdict = canProductStatus(product.status, status, { storeApproved: store.status === 'approved' });
        if (verdict === 'store_not_approved') conflict('store_not_approved');
        if (verdict !== 'ok') return send(res, { ok: false, error: { code: 400, message: verdict } }, 400);
        const permissions = status === 'active' ? publicDoc(store.ownerId) : privateDoc(store.ownerId);
        result = await databases.updateDocument(DATABASE, 'products', product.$id, { status }, permissions);
        break;
      }
      case 'store.review': {
        if (!caller.labels.includes('admin')) forbidden('admin_required');
        const { storeId, decision } = validate('store.review', data);
        const store = await fetchOne(databases, 'stores', storeId, 'store');
        const reviewed = { reviewedBy: caller.id, reviewedAt: new Date().toISOString() };
        if (decision === 'suspend') {
          const hidden = await rewriteProductPermissions(databases, store, privateDoc(store.ownerId));
          result = await databases.updateDocument(DATABASE, 'stores', store.$id, { ...reviewed, status: 'suspended' }, privateDoc(store.ownerId));
          log?.(`store.review ${store.$id} -> suspended; ${hidden} active products hidden`);
        } else {
          result = await databases.updateDocument(DATABASE, 'stores', store.$id, { ...reviewed, status: 'approved' }, publicDoc(store.ownerId));
          const shown = await rewriteProductPermissions(databases, store, publicDoc(store.ownerId));
          log?.(`store.review ${store.$id} -> approved; ${shown} active products public`);
        }
        break;
      }
      case 'order.create': {
        const fields = validate('order.create', data);
        // Treat blank keys as "no key" so we never store/index an empty string.
        const idempotencyKey = fields.idempotencyKey && fields.idempotencyKey.trim() ? fields.idempotencyKey : null;
        // Idempotency: if the buyer re-submits with the same key, return the existing order
        // without re-decrementing stock or creating a duplicate.
        if (idempotencyKey) {
          const existing = await findExistingOrder(databases, caller.id, idempotencyKey);
          if (existing) {
            result = { orderId: existing.$id, totalCentavos: existing.totalCentavos };
            break;
          }
        }
        const store = await fetchOne(databases, 'stores', fields.storeId, 'store');
        if (store.status !== 'approved') conflict('store_not_approved');
        const requested = fields.items;
        const products = [];
        for (const item of requested) {
          const product = await fetchOne(databases, 'products', item.productId, 'product');
          if (product.storeId !== store.$id) conflict('mixed_store_items');
          if (product.status !== 'active') conflict('product_not_active');
          if (product.stock < item.quantity) conflict('insufficient_stock');
          products.push({ product, quantity: item.quantity });
        }
        const decremented = [];
        try {
          for (const { product, quantity } of products) {
            // Atomic decrement with a floor of 0 prevents overselling under concurrency.
            await databases.decrementDocumentAttribute(DATABASE, 'products', product.$id, 'stock', quantity, 0);
            decremented.push({ productId: product.$id, quantity });
          }
        } catch (err) {
          for (const d of decremented) {
            try { await databases.incrementDocumentAttribute(DATABASE, 'products', d.productId, 'stock', d.quantity); }
            catch (cleanupErr) { error(`order.create: failed to restore stock for ${d.productId}: ${cleanupErr?.message ?? cleanupErr}`); }
          }
          conflict('insufficient_stock');
        }
        let subtotal = 0;
        const itemDocs = products.map(({ product, quantity }) => {
          const lineTotal = product.priceCentavos * quantity;
          subtotal += lineTotal;
          return { productId: product.$id, storeId: store.$id, name: product.name, unit: product.unit, priceCentavos: product.priceCentavos, quantity, lineTotalCentavos: lineTotal };
        });
        // Create the order and its items as one unit. If any write fails, undo the
        // writes already made (items, then the order) and restore stock before
        // surfacing the error, so a retry starts from a clean slate.
        let order;
        const createdItemIds = [];
        try {
          order = await databases.createDocument(DATABASE, 'orders', ID.unique(), {
            buyerId: caller.id, storeId: store.$id, status: 'pending',
            subtotalCentavos: subtotal, deliveryFeeCentavos: 0, totalCentavos: subtotal,
            deliveryAddress: fields.deliveryAddress ?? null, municipality: fields.municipality ?? null, notes: fields.notes ?? null,
            idempotencyKey: idempotencyKey,
          });
          for (const item of itemDocs) {
            const itemDoc = await databases.createDocument(DATABASE, 'order_items', ID.unique(), { ...item, orderId: order.$id });
            createdItemIds.push(itemDoc.$id);
          }
        } catch (err) {
          for (const itemId of createdItemIds) {
            try { await databases.deleteDocument(DATABASE, 'order_items', itemId); }
            catch (cleanupErr) { error(`order.create: failed to delete order_item ${itemId}: ${cleanupErr?.message ?? cleanupErr}`); }
          }
          if (order) {
            try { await databases.deleteDocument(DATABASE, 'orders', order.$id); }
            catch (cleanupErr) { error(`order.create: failed to delete order ${order.$id}: ${cleanupErr?.message ?? cleanupErr}`); }
          }
          for (const d of decremented) {
            try { await databases.incrementDocumentAttribute(DATABASE, 'products', d.productId, 'stock', d.quantity); }
            catch (cleanupErr) { error(`order.create: failed to restore stock for ${d.productId}: ${cleanupErr?.message ?? cleanupErr}`); }
          }
          // A duplicate key on an item write is not an idempotent race — the order
          // document is already ours — so it falls through as a 500 after rollback.
          // A duplicate idempotency key means a concurrent submit won the race: its
          // order is the one to return, and our stock changes were just undone.
          const existing = !order && idempotencyKey && isDuplicateKeyError(err)
            ? await waitForExistingOrder(databases, caller.id, idempotencyKey)
            : null;
          if (!existing) throw err;
          // Distinct marker so a test can prove the duplicate-key fallback ran
          // (as opposed to the request succeeding via the idempotency pre-check).
          log?.(`order.create: duplicate-key fallback returned order ${existing.$id} for idempotencyKey ${idempotencyKey}`);
          result = { orderId: existing.$id, totalCentavos: existing.totalCentavos };
          break;
        }
        // Create a Stripe PaymentIntent for this order so the client can complete checkout.
        let paymentIntentId = null;
        let clientSecret = null;
        try {
          const paymentIntent = await stripe.paymentIntents.create({
            amount: subtotal,
            currency: 'usd', // TODO: make configurable per store currency
            receipt_email: caller.email || undefined,
            metadata: { order_id: order.$id },
          });
          paymentIntentId = paymentIntent.id;
          clientSecret = paymentIntent.client_secret;
        } catch (stripeErr) {
          log?.(`order.create: failed to create PaymentIntent for ${order.$id}: ${stripeErr?.message}`);
          // Continue anyway – the order is still created; payment can be retried later.
        }
        // Persist payment intent details on the order document.
        if (paymentIntentId) {
          try {
            await databases.updateDocument(DATABASE, 'orders', order.$id, {
              paymentIntentId,
              clientSecret,
            });
          } catch (updateErr) {
            log?.(`order.create: failed to store payment intent on order ${order.$id}: ${updateErr?.message}`);
          }
        }
        result = {
          orderId: order.$id,
          totalCentavos: subtotal,
          paymentIntentId,
          clientSecret,
        };
        break;
      }
      case 'order.listMine': {
        const safe = data && typeof data === 'object' && !Array.isArray(data) ? data : {};
        const { limit, offset } = validate('order.listMine', safe, { allowEmpty: true });
        const l = limit ?? 25; const o = offset ?? 0;
        const r = await databases.listDocuments(DATABASE, 'orders', [...ordersByBuyer(caller.id), Query.limit(l), Query.offset(o)]);
        result = { documents: r.documents, total: r.total };
        break;
      }
      case 'order.listForStore': {
        const { storeId, limit, offset } = validate('order.listForStore', data, { allowEmpty: true });
        const store = await fetchOne(databases, 'stores', storeId, 'store');
        if (store.ownerId !== caller.id && !caller.labels.includes('admin')) forbidden('store_owner_required');
        const l = limit ?? 25; const o = offset ?? 0;
        const r = await databases.listDocuments(DATABASE, 'orders', [...ordersByStore(storeId), Query.limit(l), Query.offset(o)]);
        result = { documents: r.documents, total: r.total };
        break;
      }
      case 'order.listAll': {
        if (!caller.labels.includes('admin')) forbidden('admin_required');
        const safe = data && typeof data === 'object' && !Array.isArray(data) ? data : {};
        const { status, limit, offset } = validate('order.listAll', safe, { allowEmpty: true });
        const l = limit ?? 25; const o = offset ?? 0;
        const queries = status ? ordersByStatus(status) : [Query.orderDesc('$id')];
        const r = await databases.listDocuments(DATABASE, 'orders', [...queries, Query.limit(l), Query.offset(o)]);
        result = { documents: r.documents, total: r.total };
        break;
      }
      default:
        return send(res, { ok: false, error: { code: 400, message: 'unknown_action' } }, 400);
    }
    return send(res, { ok: true, data: result }, 200);
  } catch (err) {
    if (err instanceof ApiError) return send(res, { ok: false, error: { code: err.status, message: err.message } }, err.status);
    error(`market-api ${action} failed: ${err?.message ?? err}`);
    return send(res, { ok: false, error: { code: 500, message: String(err?.message ?? err) } }, 500);
  }
};

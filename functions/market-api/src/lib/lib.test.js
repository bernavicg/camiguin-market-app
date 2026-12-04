import test from 'node:test';
import assert from 'node:assert/strict';

import { validate } from './validate.js';
import { canProductStatus, canOrderStatus } from './transitions.js';
import { listAll } from './list-all.js';
import { activeProductsOf } from './queries.js';
import { resolveCaller } from './caller.js';
import { ApiError } from './errors.js';
import { Account, Databases } from 'node-appwrite';
import handler from '../app.js';

const rejects = (fn, message) => {
  try {
    fn();
  } catch (err) {
    assert.ok(err instanceof ApiError, `expected ApiError, got ${err}`);
    assert.equal(err.status, 400);
    if (message) assert.equal(err.message, message);
    return;
  }
  assert.fail('expected a rejection');
};

test('store.create rejects a client-supplied status', () => {
  rejects(
    () => validate('store.create', { name: 'Sari-sari', slug: 'sari-sari', status: 'approved' }),
    'field_not_allowed:status',
  );
});

test('store.create requires name and slug', () => {
  rejects(() => validate('store.create', { name: 'Sari-sari' }), 'missing_field:slug');
});

test('slug must be lowercase and hyphenated', () => {
  rejects(() => validate('store.create', { name: 'X', slug: 'Not A Slug' }), 'slug_invalid');
  assert.equal(validate('store.create', { name: 'X', slug: 'ok-slug' }).slug, 'ok-slug');
});

test('prices are non-negative integer centavos', () => {
  const base = {
    storeId: 'store_1',
    categoryId: 'cat_1',
    name: 'Camote',
    unit: 'kg',
    stock: 3,
  };
  rejects(() => validate('product.create', { ...base, priceCentavos: 12.5 }), 'priceCentavos_invalid');
  rejects(() => validate('product.create', { ...base, priceCentavos: -1 }), 'priceCentavos_invalid');
  assert.equal(validate('product.create', { ...base, priceCentavos: 2500 }).priceCentavos, 2500);
});

test('unit is restricted to the Camiguin market list', () => {
  rejects(
    () =>
      validate('product.create', {
        storeId: 'store_1',
        categoryId: 'cat_1',
        name: 'Camote',
        priceCentavos: 2500,
        unit: 'sack',
        stock: 1,
      }),
    'unit_invalid',
  );
});

test('media references are refused until the R2 step', () => {
  rejects(
    () => validate('store.create', { name: 'X', slug: 'x', logoFileId: 'file_123' }),
    'media_not_supported_in_m1',
  );
  assert.equal(
    validate('store.create', { name: 'X', slug: 'x', logoFileId: null }).logoFileId,
    null,
  );
});

test('partial updates keep only the provided fields and reject empty sets', () => {
  assert.deepEqual(validate('store.update', { storeId: 's1', name: 'New' }), {
    storeId: 's1',
    name: 'New',
  });
  rejects(() => validate('store.update', { storeId: 's1' }), 'no_fields_to_update');
  rejects(
    () => validate('store.update', { storeId: 's1', status: 'approved' }),
    'field_not_allowed:status',
  );
});

test('an existing profile may be edited without re-sending displayName', () => {
  assert.deepEqual(validate('profile.upsert', { bio: 'hello' }, { partial: true }), {
    bio: 'hello',
  });
  rejects(() => validate('profile.upsert', { bio: 'hello' }), 'missing_field:displayName');
});

test('image lists are capped at six', () => {
  const ids = Array.from({ length: 7 }, (_, i) => `file_${i}`);
  rejects(
    () => validate('product.update', { productId: 'p1', imageIds: ids }),
    'imageIds_invalid',
  );
});

test('product status transitions respect the store state', () => {
  assert.equal(canProductStatus('draft', 'active', { storeApproved: true }), 'ok');
  assert.equal(
    canProductStatus('draft', 'active', { storeApproved: false }),
    'store_not_approved',
  );
  assert.equal(canProductStatus('active', 'archived', { storeApproved: true }), 'ok');
  assert.equal(
    canProductStatus('archived', 'active', { storeApproved: true }),
    'invalid_transition',
  );
  assert.equal(canProductStatus('active', 'active', { storeApproved: true }), 'ok');
  assert.equal(canProductStatus('active', 'active', { storeApproved: false }), 'ok');
});

test('listAll reads every page instead of stopping at the first', async () => {
  const total = 250;
  const offsets = [];
  const fake = {
    listDocuments: async (_database, _collection, queries) => {
      // node-appwrite queries are JSON strings like '{"method":"limit","values":[100]}'.
      const read = (method) => {
        for (const query of queries) {
          if (typeof query !== 'string') continue;
          let parsed;
          try {
            parsed = JSON.parse(query);
          } catch {
            continue;
          }
          if (parsed?.method === method) return Number(parsed.values?.[0]);
        }
        return null;
      };
      const offset = read('offset') ?? 0;
      const limit = read('limit') ?? 25;
      offsets.push(offset);
      const documents = Array.from(
        { length: Math.max(0, Math.min(limit, total - offset)) },
        (_, index) => ({ $id: `doc_${offset + index}` }),
      );
      return { total, documents };
    },
  };

  const documents = await listAll(fake, 'market', 'products', ['equal("storeId","s1")']);
  assert.equal(documents.length, total);
  assert.deepEqual(offsets, [0, 100, 200]);
});

test('the active-product query is ordered by $id for deterministic paging', () => {
  const queries = activeProductsOf('store_1').map((query) => JSON.parse(query));
  assert.deepEqual(
    queries.filter((query) => query.method === 'equal'),
    [
      { method: 'equal', attribute: 'storeId', values: ['store_1'] },
      { method: 'equal', attribute: 'status', values: ['active'] },
    ],
  );
  assert.deepEqual(
    queries.filter((query) => String(query.method).startsWith('order')),
    [{ method: 'orderAsc', attribute: '$id' }],
  );
});

test('resolveCaller fails closed without a JWT (no network)', async () => {
  const caller = await resolveCaller({
    headers: { 'x-appwrite-user-id': 'spoofed-user' },
    endpoint: 'https://example.invalid/v1',
    projectId: 'project',
  });
  assert.equal(caller, null);
});

test('order.create requires storeId and items', () => {
  rejects(() => validate('order.create', {}), 'missing_field:storeId');
  rejects(() => validate('order.create', { storeId: 'store_1' }), 'missing_field:items');
});

test('order items require a valid productId and positive quantity', () => {
  rejects(
    () => validate('order.create', { storeId: 'store_1', items: [{ productId: 'p1', quantity: 0 }] }),
    'items_invalid',
  );
  rejects(
    () => validate('order.create', { storeId: 'store_1', items: [{ productId: 'bad id', quantity: 1 }] }),
    'items_invalid',
  );
  const out = validate('order.create', { storeId: 'store_1', items: [{ productId: 'p1', quantity: 2 }] });
  assert.deepEqual(out.items, [{ productId: 'p1', quantity: 2 }]);
});

test('order.create rejects an empty items array', () => {
  rejects(
    () => validate('order.create', { storeId: 'store_1', items: [] }),
    'items_invalid',
  );
});

test('order status transitions follow the fulfillment flow', () => {
  assert.equal(canOrderStatus('pending', 'confirmed'), 'ok');
  assert.equal(canOrderStatus('confirmed', 'shipped'), 'ok');
  assert.equal(canOrderStatus('shipped', 'delivered'), 'ok');
  assert.equal(canOrderStatus('pending', 'cancelled'), 'ok');
  assert.equal(canOrderStatus('confirmed', 'cancelled'), 'ok');
  assert.equal(canOrderStatus('delivered', 'cancelled'), 'invalid_transition');
  assert.equal(canOrderStatus('cancelled', 'pending'), 'invalid_transition');
  assert.equal(canOrderStatus('pending', 'pending'), 'ok');
  assert.equal(canOrderStatus('bogus', 'confirmed'), 'invalid_status');
});

test('order.cancel requires orderId and accepts an optional reason', () => {
  rejects(() => validate('order.cancel', {}), 'missing_field:orderId');
  assert.deepEqual(validate('order.cancel', { orderId: 'o1', reason: 'changed mind' }), {
    orderId: 'o1',
    reason: 'changed mind',
  });
});

test('order list actions accept optional limit and offset', () => {
  assert.deepEqual(validate('order.listMine', {}, { allowEmpty: true }), {});
  assert.deepEqual(validate('order.listMine', { limit: 10, offset: 20 }, { allowEmpty: true }), { limit: 10, offset: 20 });
  rejects(() => validate('order.listMine', { limit: 0 }), 'limit_invalid');
  rejects(() => validate('order.listMine', { limit: 101 }), 'limit_invalid');
});

// Stubs the node-appwrite prototypes app.js constructs, so order.create runs
// without network, and its second order_items write throws `failure`.
const stubOrderCreate = async (failure) => {
  const calls = { listed: 0, decremented: 0, createdItems: [], deleted: [], incremented: [] };
  const originals = {
    accountGet: Account.prototype.get,
    listDocuments: Databases.prototype.listDocuments,
    getDocument: Databases.prototype.getDocument,
    createDocument: Databases.prototype.createDocument,
    deleteDocument: Databases.prototype.deleteDocument,
    incrementDocumentAttribute: Databases.prototype.incrementDocumentAttribute,
    decrementDocumentAttribute: Databases.prototype.decrementDocumentAttribute,
  };
  let itemWrites = 0;
  // Minimal stubs: only what order.create reads. The pre-check lists once and
  // finds nothing, so the action proceeds as a fresh submit.
  Account.prototype.get = async () => ({ $id: 'buyer_1' });
  Databases.prototype.listDocuments = async () => {
    calls.listed += 1;
    return { documents: [] };
  };
  Databases.prototype.getDocument = async (_database, collection, id) => {
    if (collection === 'stores') return { $id: id, status: 'approved' };
    if (collection === 'products') {
      return {
        $id: id,
        storeId: 'store_1',
        status: 'active',
        stock: 10,
        name: id,
        unit: 'kg',
        priceCentavos: 2500,
      };
    }
    throw new Error(`unexpected getDocument: ${collection}`);
  };
  Databases.prototype.decrementDocumentAttribute = async () => {
    calls.decremented += 1;
  };
  Databases.prototype.createDocument = async (_database, collection) => {
    if (collection === 'orders') return { $id: 'order_partial_1' };
    if (collection === 'order_items') {
      itemWrites += 1;
      if (itemWrites === 2) throw failure;
      calls.createdItems.push('item_1');
      return { $id: 'item_1' };
    }
    throw new Error(`unexpected createDocument: ${collection}`);
  };
  Databases.prototype.deleteDocument = async (_database, collection, id) => {
    calls.deleted.push([collection, id]);
  };
  Databases.prototype.incrementDocumentAttribute = async (_database, collection, id, attribute, amount) => {
    calls.incremented.push({ collection, id, attribute, amount });
  };

  try {
    const res = { json: (payload, status) => ({ status, payload }) };
    const response = await handler({
      req: {
        body: JSON.stringify({
          action: 'order.create',
          data: {
            storeId: 'store_1',
            idempotencyKey: 'dup-key',
            items: [
              { productId: 'product_1', quantity: 2 },
              { productId: 'product_2', quantity: 1 },
            ],
          },
        }),
        headers: { 'x-appwrite-user-jwt': 'stub-jwt' },
      },
      res,
      log: () => {},
      error: () => {},
    });
    return { response, calls };
  } finally {
    Account.prototype.get = originals.accountGet;
    Databases.prototype.listDocuments = originals.listDocuments;
    Databases.prototype.getDocument = originals.getDocument;
    Databases.prototype.createDocument = originals.createDocument;
    Databases.prototype.deleteDocument = originals.deleteDocument;
    Databases.prototype.incrementDocumentAttribute = originals.incrementDocumentAttribute;
    Databases.prototype.decrementDocumentAttribute = originals.decrementDocumentAttribute;
  }
};

test('order.create removes the partial order and restores stock when an order_items write fails', async () => {
  const env = {
    APPWRITE_FUNCTION_API_ENDPOINT: process.env.APPWRITE_FUNCTION_API_ENDPOINT,
    APPWRITE_FUNCTION_PROJECT_ID: process.env.APPWRITE_FUNCTION_PROJECT_ID,
    APPWRITE_API_KEY: process.env.APPWRITE_API_KEY,
  };
  process.env.APPWRITE_FUNCTION_API_ENDPOINT = 'https://example.invalid/v1';
  process.env.APPWRITE_FUNCTION_PROJECT_ID = 'project-test';
  process.env.APPWRITE_API_KEY = 'test-key';

  // Both a plain failure and a duplicate-key failure roll the partial order back;
  // the duplicate-key one must not be mistaken for an idempotent winner, because
  // the order document itself had already been created.
  const duplicateKey = Object.assign(new Error('duplicate key'), {
    code: 409,
    type: 'document_already_exists',
  });

  try {
    for (const failure of [duplicateKey, new Error('item write failed')]) {
      const label = failure.message;
      const { response, calls } = await stubOrderCreate(failure);

      assert.equal(response.payload.ok, false, `${label}: expected a failed response`);
      assert.equal(response.payload.error.code, 500, `${label}: code`);
      assert.equal(response.payload.error.message, failure.message, `${label}: message`);
      assert.equal(calls.listed, 1, `${label}: no winner lookup after the failed item write`);
      assert.deepEqual(
        calls.deleted,
        [
          ['order_items', 'item_1'],
          ['orders', 'order_partial_1'],
        ],
        `${label}: deletions`,
      );
      assert.deepEqual(
        calls.incremented,
        [
          { collection: 'products', id: 'product_1', attribute: 'stock', amount: 2 },
          { collection: 'products', id: 'product_2', attribute: 'stock', amount: 1 },
        ],
        `${label}: stock restores`,
      );
      assert.equal(calls.decremented, 2, `${label}: decrements`);
      assert.deepEqual(calls.createdItems, ['item_1'], `${label}: created items`);
    }
  } finally {
    for (const [name, value] of Object.entries(env)) {
      if (value === undefined) delete process.env[name];
      else process.env[name] = value;
    }
  }
});

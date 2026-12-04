import process from 'node:process';
import { publicDoc } from '../functions/market-api/src/lib/permissions.js';
import {
  Account,
  Client,
  Databases,
  Functions,
  ID,
  Permission,
  Query,
  Role,
  Users,
} from 'node-appwrite';

const ENDPOINT = process.env.APPWRITE_ENDPOINT;
const PROJECT_ID = process.env.APPWRITE_PROJECT_ID;
const API_KEY = process.env.APPWRITE_API_KEY;

if (!ENDPOINT || !PROJECT_ID || !API_KEY) {
  console.error(
    'm2-orders: set APPWRITE_ENDPOINT, APPWRITE_PROJECT_ID and APPWRITE_API_KEY (see .env.example)',
  );
  process.exit(1);
}

const DB = 'market';
const FUNCTION_ID = 'market-api24';
const run = Date.now().toString(36);

const server = new Client().setEndpoint(ENDPOINT).setProject(PROJECT_ID).setKey(API_KEY);
const users = new Users(server);
const databases = new Databases(server);
const anon = new Client().setEndpoint(ENDPOINT).setProject(PROJECT_ID);
const anonDatabases = new Databases(anon);

const cleanup = { users: [], documents: [] };
const track = (collection, id) => {
  cleanup.documents.push([collection, id]);
  return id;
};

class Expectation extends Error {}

const makeUser = async (label, name) => {
  const email = `m2-${run}-${name}@example.com`;
  const password = `Pw-${run}-${name}-9x`;
  const user = await users.create(ID.unique(), email, undefined, password, name);
  cleanup.users.push(user.$id);
  await users.updateLabels(user.$id, [label]);

  const jwt = await users.createJWT(user.$id);
  const client = new Client().setEndpoint(ENDPOINT).setProject(PROJECT_ID).setJWT(jwt.jwt);
  return { id: user.$id, name, client };
};

const call = async (client, action, data, async = false) => {
  const execution = await new Functions(client).createExecution(
    FUNCTION_ID,
    JSON.stringify({ action, data }),
    async,
  );
  let body = {};
  try {
    body = JSON.parse(execution.responseBody || '{}');
  } catch {
    body = {};
  }
  return { status: execution.responseStatusCode ?? body?.error?.code ?? 0, body, executionId: execution.$id };
};

const isAuthError = (err) => err?.code === 401 || err?.code === 403 || err?.code === 404;

const deniedRead = async (read, what) => {
  try {
    const result = await read();
    if (Array.isArray(result?.documents) && result.documents.length === 0) return;
    throw new Expectation(`${what}: expected denial, the read succeeded`);
  } catch (err) {
    if (err instanceof Expectation) throw err;
    if (isAuthError(err)) return;
    throw err;
  }
};

const deniedCall = async (client, action, data, what) => {
  const { status, body } = await call(client, action, data);
  if (status >= 400) return body;
  throw new Expectation(`${what}: expected denial, got ${status}`);
};

const allowedCall = async (client, action, data, what) => {
  const { status, body } = await call(client, action, data);
  if (status < 400 && body?.ok) return body.data;
  const reason = body?.error?.message ?? 'unknown';
  throw new Expectation(`${what}: expected success, got ${status} (${reason})`);
};

const productInput = (storeId, categoryId, name) => ({
  storeId,
  categoryId,
  name,
  priceCentavos: 2500,
  unit: 'kg',
  stock: 10,
});

const main = async () => {
  const results = [];
  // M2_ONLY=14 reruns just the tests whose name starts with that prefix.
  const only = process.env.M2_ONLY;
  const test = async (name, fn) => {
    if (only && !name.startsWith(only)) {
      results.push([name, 'skipped']);
      return;
    }
    try {
      await fn();
      results.push([name, 'ok']);
    } catch (err) {
      results.push([name, `FAIL: ${err.message}`]);
    }
  };

  try {
    const admin = await makeUser('admin', 'admin');
    const buyer = await makeUser('buyer', 'buyer');
    const buyer2 = await makeUser('buyer', 'buyer2');
    const sellerA = await makeUser('seller', 'sellera');
    const sellerB = await makeUser('seller', 'sellerb');

    const category = await databases.createDocument(
      DB,
      'categories',
      ID.unique(),
      { name: `M2 ${run}`, slug: `m2-${run}`, sortOrder: 99 },
      [Permission.read(Role.any())],
    );
    track('categories', category.$id);

    for (const u of [buyer, buyer2, sellerA, sellerB]) {
      const p = await allowedCall(u.client, 'profile.upsert', { displayName: u.name }, `profile ${u.name}`);
      track('profiles', p.$id);
    }

    const storeA = await allowedCall(
      sellerA.client,
      'store.create',
      { name: `Store A ${run}`, slug: `store-a-${run}` },
      'store A',
    );
    track('stores', storeA.$id);

    const storeB = await allowedCall(
      sellerB.client,
      'store.create',
      { name: `Store B ${run}`, slug: `store-b-${run}` },
      'store B',
    );
    track('stores', storeB.$id);

    await allowedCall(admin.client, 'store.review', { storeId: storeA.$id, decision: 'approve' }, 'approve A');
    await allowedCall(admin.client, 'store.review', { storeId: storeB.$id, decision: 'approve' }, 'approve B');

    const productA = await allowedCall(
      sellerA.client,
      'product.create',
      productInput(storeA.$id, category.$id, 'Camote A'),
      'product A',
    );
    track('products', productA.$id);
    await allowedCall(sellerA.client, 'product.setStatus', { productId: productA.$id, status: 'active' }, 'activate A');

    const productDraft = await allowedCall(
      sellerA.client,
      'product.create',
      productInput(storeA.$id, category.$id, 'Draft A'),
      'draft A',
    );
    track('products', productDraft.$id);

    const productB = await allowedCall(
      sellerB.client,
      'product.create',
      productInput(storeB.$id, category.$id, 'Camote B'),
      'product B',
    );
    track('products', productB.$id);
    await allowedCall(sellerB.client, 'product.setStatus', { productId: productB.$id, status: 'active' }, 'activate B');

    // 1. buyer can create an order from in-stock products
    await test('1 buyer can create an order from in-stock products', async () => {
      const before = await databases.getDocument(DB, 'products', productA.$id);
      const order = await allowedCall(
        buyer.client,
        'order.create',
        { storeId: storeA.$id, items: [{ productId: productA.$id, quantity: 2 }] },
        'create order A',
      );
      track('orders', order.orderId);
      if (order.totalCentavos !== 5000) throw new Expectation(`1: total ${order.totalCentavos}`);
      const after = await databases.getDocument(DB, 'products', productA.$id);
      if (after.stock !== before.stock - 2) {
        throw new Expectation(`1: stock ${after.stock} (expected ${before.stock - 2})`);
      }
      const fetched = await allowedCall(buyer.client, 'order.get', { orderId: order.orderId }, 'get order');
      if (fetched.status !== 'pending') throw new Expectation(`1: status ${fetched.status}`);
      if (!Array.isArray(fetched.items) || fetched.items.length !== 1) {
        throw new Expectation('1: expected 1 item');
      }
    });

    // 2. mixed-store items rejected
    await test('2 order.create rejects mixed-store items', async () => {
      const before = await databases.getDocument(DB, 'products', productA.$id);
      const { status, body } = await call(buyer.client, 'order.create', {
        storeId: storeA.$id,
        items: [
          { productId: productA.$id, quantity: 1 },
          { productId: productB.$id, quantity: 1 },
        ],
      });
      if (status !== 409 || body?.error?.message !== 'mixed_store_items') {
        throw new Expectation(`2: expected 409 mixed_store_items, got ${status} (${body?.error?.message})`);
      }
      const after = await databases.getDocument(DB, 'products', productA.$id);
      if (after.stock !== before.stock) throw new Expectation('2: stock changed on rejected order');
    });

    // 3. insufficient stock rejected, no decrement
    await test('3 order.create rejects insufficient stock', async () => {
      const before = await databases.getDocument(DB, 'products', productA.$id);
      const { status, body } = await call(buyer.client, 'order.create', {
        storeId: storeA.$id,
        items: [{ productId: productA.$id, quantity: before.stock + 1 }],
      });
      if (status !== 409 || body?.error?.message !== 'insufficient_stock') {
        throw new Expectation(`3: expected 409 insufficient_stock, got ${status} (${body?.error?.message})`);
      }
      const after = await databases.getDocument(DB, 'products', productA.$id);
      if (after.stock !== before.stock) throw new Expectation('3: stock changed on rejected order');
    });

    // 4. inactive/archived product rejected
    await test('4 order.create rejects inactive products', async () => {
      const { status, body } = await call(buyer.client, 'order.create', {
        storeId: storeA.$id,
        items: [{ productId: productDraft.$id, quantity: 1 }],
      });
      if (status !== 409 || body?.error?.message !== 'product_not_active') {
        throw new Expectation(`4: expected 409 product_not_active, got ${status} (${body?.error?.message})`);
      }
    });

    // 5. buyer cannot read another buyer's order
    await test('5 buyer cannot read another buyer order', async () => {
      const order = await allowedCall(
        buyer.client,
        'order.create',
        { storeId: storeA.$id, items: [{ productId: productA.$id, quantity: 1 }] },
        'create for buyer2 test',
      );
      track('orders', order.orderId);
      await deniedRead(
        () => buyer2.client && new Databases(buyer2.client).getDocument(DB, 'orders', order.orderId),
        'other buyer order',
      );
      const { status } = await call(buyer2.client, 'order.get', { orderId: order.orderId });
      if (status < 400) throw new Expectation(`5: expected denial, got ${status}`);
    });

    // 6. seller sees only own store's orders
    await test('6 seller sees only own store orders', async () => {
      const listA = await allowedCall(sellerA.client, 'order.listForStore', { storeId: storeA.$id }, 'list A');
      const listB = await call(sellerA.client, 'order.listForStore', { storeId: storeB.$id });
      if (listB.status < 400) throw new Expectation('6: seller A read store B orders');
      if (!Array.isArray(listA.documents)) throw new Expectation('6: bad list');
      for (const o of listA.documents) {
        if (o.storeId !== storeA.$id) throw new Expectation('6: foreign store in list');
      }
    });

    // 7. admin sees all orders
    await test('7 admin sees all orders', async () => {
      const all = await allowedCall(admin.client, 'order.listAll', {}, 'admin list all');
      if (typeof all.total !== 'number') throw new Expectation('7: missing total');
    });

    // 8. status transitions enforced
    await test('8 invalid status transition rejected', async () => {
      const order = await allowedCall(
        buyer.client,
        'order.create',
        { storeId: storeA.$id, items: [{ productId: productA.$id, quantity: 1 }] },
        'create for transition test',
      );
      track('orders', order.orderId);
      // pending -> shipped is not allowed (must confirm first)
      const { status, body } = await call(sellerA.client, 'order.ship', { orderId: order.orderId });
      if (status !== 400) throw new Expectation(`8: expected 400, got ${status} (${body?.error?.message})`);
    });

    // 9. seller can confirm/ship/deliver; buyer cannot
    await test('9 seller fulfills order, buyer cannot', async () => {
      const order = await allowedCall(
        buyer.client,
        'order.create',
        { storeId: storeA.$id, items: [{ productId: productA.$id, quantity: 1 }] },
        'create for fulfill test',
      );
      track('orders', order.orderId);
      await deniedCall(buyer.client, 'order.confirm', { orderId: order.orderId }, 'buyer confirm');
      await allowedCall(sellerA.client, 'order.confirm', { orderId: order.orderId }, 'seller confirm');
      await allowedCall(sellerA.client, 'order.ship', { orderId: order.orderId }, 'seller ship');
      await allowedCall(sellerA.client, 'order.deliver', { orderId: order.orderId }, 'seller deliver');
      const fetched = await allowedCall(buyer.client, 'order.get', { orderId: order.orderId }, 'get delivered');
      if (fetched.status !== 'delivered') throw new Expectation(`9: status ${fetched.status}`);
    });

    // 10. cancel by buyer restores stock (only pending)
    await test('10 buyer cancel restores stock', async () => {
      const before = await databases.getDocument(DB, 'products', productA.$id);
      const order = await allowedCall(
        buyer.client,
        'order.create',
        { storeId: storeA.$id, items: [{ productId: productA.$id, quantity: 3 }] },
        'create for cancel test',
      );
      track('orders', order.orderId);
      const mid = await databases.getDocument(DB, 'products', productA.$id);
      if (mid.stock !== before.stock - 3) throw new Expectation('10: stock not decremented');
      await allowedCall(buyer.client, 'order.cancel', { orderId: order.orderId, reason: 'changed mind' }, 'buyer cancel');
      const after = await databases.getDocument(DB, 'products', productA.$id);
      if (after.stock !== before.stock) throw new Expectation(`10: stock ${after.stock} (expected ${before.stock})`);
      const fetched = await allowedCall(buyer.client, 'order.get', { orderId: order.orderId }, 'get cancelled');
      if (fetched.status !== 'cancelled') throw new Expectation(`10: status ${fetched.status}`);
    });

    // 11. delivered order cannot be cancelled
    await test('11 delivered order cannot be cancelled', async () => {
      const order = await allowedCall(
        buyer.client,
        'order.create',
        { storeId: storeA.$id, items: [{ productId: productA.$id, quantity: 1 }] },
        'create for no-cancel test',
      );
      track('orders', order.orderId);
      await allowedCall(sellerA.client, 'order.confirm', { orderId: order.orderId }, 'confirm');
      await allowedCall(sellerA.client, 'order.ship', { orderId: order.orderId }, 'ship');
      await allowedCall(sellerA.client, 'order.deliver', { orderId: order.orderId }, 'deliver');
      const { status, body } = await call(buyer.client, 'order.cancel', { orderId: order.orderId });
      if (status !== 400) throw new Expectation(`11: expected 400, got ${status} (${body?.error?.message})`);
    });

    // 12. pagination: >100 orders for one store
    await test('12 pagination over 101 orders and cancel-all restores stock', async () => {
      // product with enough stock
      const bulkProduct = await allowedCall(
        sellerA.client,
        'product.create',
        { ...productInput(storeA.$id, category.$id, 'Bulk'), stock: 500 },
        'bulk product',
      );
      track('products', bulkProduct.$id);
      await allowedCall(sellerA.client, 'product.setStatus', { productId: bulkProduct.$id, status: 'active' }, 'activate bulk');

      const total = 101;
      const orderIds = [];
      const beforeStock = (await databases.getDocument(DB, 'products', bulkProduct.$id)).stock;

      for (let i = 0; i < total; i += 1) {
        const o = await allowedCall(
          buyer.client,
          'order.create',
          { storeId: storeA.$id, items: [{ productId: bulkProduct.$id, quantity: 1 }] },
          `bulk order ${i}`,
        );
        track('orders', o.orderId);
        orderIds.push(o.orderId);
      }

      const page1 = await allowedCall(
        sellerA.client,
        'order.listForStore',
        { storeId: storeA.$id, limit: 100, offset: 0 },
        'page1',
      );
      if (!Array.isArray(page1.documents) || page1.documents.length !== 100) {
        throw new Expectation(`12: page1 length ${page1.documents?.length}`);
      }
      const page2 = await allowedCall(
        sellerA.client,
        'order.listForStore',
        { storeId: storeA.$id, limit: 100, offset: 100 },
        'page2',
      );
      if (!Array.isArray(page2.documents) || page2.documents.length < 1) {
        throw new Expectation(`12: page2 empty`);
      }

      // cancel all bulk orders to restore stock
      for (const id of orderIds) {
        await allowedCall(sellerA.client, 'order.cancel', { orderId: id }, `cancel ${id}`);
      }
      const afterStock = (await databases.getDocument(DB, 'products', bulkProduct.$id)).stock;
      if (afterStock !== beforeStock) {
        throw new Expectation(`12: stock ${afterStock} (expected ${beforeStock})`);
      }
    });

    // 13. submitting the same idempotencyKey twice returns one order and charges stock once
    await test('13 repeated idempotencyKey returns the same order', async () => {
      const idemProduct = await allowedCall(
        sellerA.client,
        'product.create',
        { ...productInput(storeA.$id, category.$id, 'Idem'), stock: 20 },
        'idempotency product',
      );
      track('products', idemProduct.$id);
      await allowedCall(sellerA.client, 'product.setStatus', { productId: idemProduct.$id, status: 'active' }, 'activate idem');

      const key = `m2-${run}-idem`;
      const payload = { storeId: storeA.$id, items: [{ productId: idemProduct.$id, quantity: 2 }], idempotencyKey: key };
      const first = await allowedCall(buyer.client, 'order.create', payload, 'idempotent order first');
      track('orders', first.orderId);
      const second = await allowedCall(buyer.client, 'order.create', payload, 'idempotent order repeat');
      if (second.orderId !== first.orderId) {
        throw new Expectation(`13: different order ${second.orderId} (expected ${first.orderId})`);
      }
      if (second.totalCentavos !== first.totalCentavos) {
        throw new Expectation(`13: total ${second.totalCentavos} (expected ${first.totalCentavos})`);
      }
      const after = await databases.getDocument(DB, 'products', idemProduct.$id);
      if (after.stock !== 18) throw new Expectation(`13: stock ${after.stock} (expected 18)`);
      const items = await databases.listDocuments(DB, 'order_items', [
        Query.equal('orderId', first.orderId),
        Query.limit(100),
      ]);
      if (items.documents.length !== 1) {
        throw new Expectation(`13: ${items.documents.length} items (expected 1)`);
      }
    });

    // 14. two concurrent submits with one idempotencyKey make one order and one item set,
    // and the losing submit must take the duplicate-key fallback (proved by its log marker).
    await test('14 concurrent repeated idempotencyKey takes the duplicate-key fallback', async () => {
      // A multi-item order widens the window: the winner spends longer on product
      // lookups and stock decrements, so the second submit's pre-check still misses.
      const raceProducts = [];
      for (let i = 0; i < 4; i += 1) {
        const product = await allowedCall(
          sellerA.client,
          'product.create',
          { ...productInput(storeA.$id, category.$id, `Race ${i}`), stock: 20 },
          `race product ${i}`,
        );
        track('products', product.$id);
        await allowedCall(sellerA.client, 'product.setStatus', { productId: product.$id, status: 'active' }, `activate race ${i}`);
        raceProducts.push(product.$id);
      }

      // Async executions are dispatched when created, so the second submit starts
      // while the first is still running (sync requests from here are serialized).
      // A serialized attempt shows up as a missing marker, so each retry uses a new
      // key; the products are reused, and each attempt still charges stock once.
      const marker = 'order.create: duplicate-key fallback';
      const functionsServer = new Functions(server);
      const maxAttempts = 3;
      let attempt = 0;
      let key = '';
      let executions = [];
      for (; attempt < maxAttempts; attempt += 1) {
        key = `m2-${run}-race-${attempt}`;
        const payload = {
          storeId: storeA.$id,
          items: raceProducts.map((productId) => ({ productId, quantity: 1 })),
          idempotencyKey: key,
        };
        const executionIds = await Promise.all([
          call(buyer.client, 'order.create', payload, true).then((res) => res.executionId),
          call(buyer.client, 'order.create', payload, true).then((res) => res.executionId),
        ]);
        executions = [];
        for (let poll = 0; poll < 40; poll += 1) {
          executions = await Promise.all(executionIds.map((id) => functionsServer.getExecution(FUNCTION_ID, id)));
          const done = executions.every((e) => e.status === 'completed');
          const marked = executions.some((e) => (e.logs ?? '').includes(marker));
          if (done && marked) break;
          await new Promise((resolve) => setTimeout(resolve, 500));
        }
        // Track whatever order the attempt created (serialized or fallback) for cleanup.
        const created = await databases.listDocuments(DB, 'orders', [
          Query.equal('buyerId', buyer.id),
          Query.equal('idempotencyKey', key),
          Query.limit(10),
        ]);
        for (const doc of created.documents) track('orders', doc.$id);
        if (executions.some((e) => (e.logs ?? '').includes(marker))) break;
      }
      if (attempt === maxAttempts) {
        throw new Expectation(
          `14: fallback did not run in ${maxAttempts} attempts; log lengths ${JSON.stringify(executions.map((e) => (e.logs ?? '').length))}`,
        );
      }
      const attempts = attempt + 1;
      for (const [i, execution] of executions.entries()) {
        if (execution.status !== 'completed') {
          throw new Expectation(`14: execution ${i} ended ${execution.status}`);
        }
        if (execution.responseStatusCode !== 200) {
          throw new Expectation(`14: execution ${i} got ${execution.responseStatusCode}: ${(execution.logs ?? '').slice(-200)}`);
        }
      }

      const orders = await databases.listDocuments(DB, 'orders', [
        Query.equal('buyerId', buyer.id),
        Query.equal('idempotencyKey', key),
        Query.limit(10),
      ]);
      if (orders.documents.length !== 1) {
        throw new Expectation(`14: ${orders.documents.length} orders (expected 1)`);
      }
      const order = orders.documents[0];
      const items = await databases.listDocuments(DB, 'order_items', [
        Query.equal('orderId', order.$id),
        Query.limit(100),
      ]);
      if (items.documents.length !== raceProducts.length) {
        throw new Expectation(`14: ${items.documents.length} order_items (expected ${raceProducts.length})`);
      }
      for (const productId of raceProducts) {
        const item = items.documents.find((doc) => doc.productId === productId);
        if (!item || item.quantity !== 1) throw new Expectation(`14: missing order_item for ${productId}`);
        const stock = (await databases.getDocument(DB, 'products', productId)).stock;
        if (stock !== 20 - attempts) {
          throw new Expectation(`14: stock ${stock} for ${productId} (expected ${20 - attempts} after ${attempts} attempts)`);
        }
      }

      // Exactly one execution may log the fallback: the loser. If neither does, the
      // submits were serialized and the duplicate-key fallback was never exercised.
      const marked = executions.filter((e) => (e.logs ?? '').includes(marker));
      if (marked.length !== 1) {
        throw new Expectation(
          `14: ${marked.length} of 2 executions logged the fallback (expected exactly 1); log lengths ${JSON.stringify(executions.map((e) => (e.logs ?? '').length))}`,
        );
      }
      if (!marked[0].logs.includes(key)) {
        throw new Expectation(`14: fallback log does not name idempotencyKey ${key}`);
      }
    });
  } finally {
    for (const [collection, id] of cleanup.documents.reverse()) {
      if (collection === 'orders') {
        try {
          const items = await databases.listDocuments(DB, 'order_items', [Query.equal('orderId', id), Query.limit(100)]);
          for (const it of items.documents) {
            try {
              await databases.deleteDocument(DB, 'order_items', it.$id);
            } catch (err) {
              console.warn(`cleanup: order_items/${it.$id}: ${err?.message ?? err}`);
            }
          }
        } catch (err) {
          console.warn(`cleanup: list order_items for ${id}: ${err?.message ?? err}`);
        }
      }
      try {
        await databases.deleteDocument(DB, collection, id);
      } catch (err) {
        console.warn(`cleanup: ${collection}/${id}: ${err?.message ?? err}`);
      }
    }
    for (const id of cleanup.users.reverse()) {
      try {
        await users.delete(id);
      } catch (err) {
        console.warn(`cleanup: user ${id}: ${err?.message ?? err}`);
      }
    }
  }

  for (const [name, result] of results) {
    if (result !== 'skipped') console.log(`${result === 'ok' ? 'ok  ' : 'FAIL'} ${name}: ${result}`);
  }
  const skipped = results.filter(([, result]) => result === 'skipped').length;
  const checked = results.length - skipped;
  const failed = results.filter(([, result]) => result !== 'ok' && result !== 'skipped').length;
  console.log(`m2-orders: ${checked - failed}/${checked} passed${skipped ? ` (${skipped} skipped)` : ''}`);
  process.exitCode = failed === 0 ? 0 : 1;
};

main().catch((err) => {
  console.error(`m2-orders aborted: ${err?.message ?? err}`);
  process.exitCode = 1;
});
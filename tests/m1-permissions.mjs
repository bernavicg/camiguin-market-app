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
    'm1-permissions: set APPWRITE_ENDPOINT, APPWRITE_PROJECT_ID and APPWRITE_API_KEY (see .env.example)',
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
  const email = `m1-${run}-${name}@example.com`;
  const password = `Pw-${run}-${name}-9x`;
  const user = await users.create(ID.unique(), email, undefined, password, name);
  cleanup.users.push(user.$id);
  await users.updateLabels(user.$id, [label]);

  const jwt = await users.createJWT(user.$id);
  const client = new Client().setEndpoint(ENDPOINT).setProject(PROJECT_ID).setJWT(jwt.jwt);
  return { id: user.$id, name, client };
};

const call = async (client, action, data) => {
  const execution = await new Functions(client).createExecution(
    FUNCTION_ID,
    JSON.stringify({ action, data }),
    false,
  );
  let body = {};
  try {
    body = JSON.parse(execution.responseBody || '{}');
  } catch {
    body = {};
  }
  return { status: execution.responseStatusCode ?? body?.error?.code ?? 0, body };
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
  const test = async (name, fn) => {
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
    const sellerA = await makeUser('seller', 'sellera');
    const sellerB = await makeUser('seller', 'sellerb');
    const buyerDb = new Databases(buyer.client);

    const category = await databases.createDocument(
      DB,
      'categories',
      ID.unique(),
      { name: `M1 ${run}`, slug: `m1-${run}`, sortOrder: 99 },
      [Permission.read(Role.any())],
    );
    track('categories', category.$id);

    const profileBuyer = await allowedCall(
      buyer.client,
      'profile.upsert',
      { displayName: 'Buyer M1' },
      'profile buyer',
    );
    track('profiles', profileBuyer.$id);

    const profileA = await allowedCall(
      sellerA.client,
      'profile.upsert',
      { displayName: 'Seller A' },
      'profile A',
    );
    track('profiles', profileA.$id);

    const profileB = await allowedCall(
      sellerB.client,
      'profile.upsert',
      { displayName: 'Seller B' },
      'profile B',
    );
    track('profiles', profileB.$id);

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

    // Only an admin can approve, and the products need their store approved before going live.
    await allowedCall(
      admin.client,
      'store.review',
      { storeId: storeA.$id, decision: 'approve' },
      'approve A',
    );
    await allowedCall(
      admin.client,
      'store.review',
      { storeId: storeB.$id, decision: 'approve' },
      'approve B',
    );

    const productA = await allowedCall(
      sellerA.client,
      'product.create',
      productInput(storeA.$id, category.$id, 'Camote A'),
      'product A',
    );
    track('products', productA.$id);
    await allowedCall(
      sellerA.client,
      'product.setStatus',
      { productId: productA.$id, status: 'active' },
      'activate A',
    );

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
    await allowedCall(
      sellerB.client,
      'product.setStatus',
      { productId: productB.$id, status: 'active' },
      'activate B',
    );

    await test('1 anonymous cannot list profiles', () =>
      deniedRead(
        () => anonDatabases.listDocuments(DB, 'profiles', [Query.limit(5)]),
        'profiles list',
      ));

    await test('2 buyer cannot read another profile', () =>
      deniedRead(
        () => buyerDb.getDocument(DB, 'profiles', profileA.$id),
        'seller A profile',
      ));

    await test('3 buyer cannot create a product', () =>
      deniedCall(
        buyer.client,
        'product.create',
        productInput(storeA.$id, category.$id, 'Hijack'),
        'buyer product.create',
      ));

    await test('4 seller A cannot update seller B product', () =>
      deniedCall(
        sellerA.client,
        'product.update',
        { productId: productB.$id, name: 'Hijack' },
        'cross-store update',
      ));

    await test('5 seller A cannot change own store status', () =>
      deniedCall(
        sellerA.client,
        'store.update',
        { storeId: storeA.$id, status: 'approved' },
        'self approval',
      ));

    await test('6 buyer cannot read a draft product', () =>
      deniedRead(
        () => buyerDb.getDocument(DB, 'products', productDraft.$id),
        'draft product',
      ));

    await test('7 anonymous can read an active product and categories', async () => {
      await anonDatabases.getDocument(DB, 'products', productA.$id);
      const categories = await anonDatabases.listDocuments(DB, 'categories', [Query.limit(5)]);
      if (categories.documents.length === 0) {
        throw new Expectation('7: categories were not readable');
      }
    });

    await test('8 an approved store is public', async () => {
      const store = await anonDatabases.getDocument(DB, 'stores', storeA.$id);
      if (store.status !== 'approved') {
        throw new Expectation(`8: store status is ${store.status}`);
      }
    });

    await test('9 an API-key execution without a user is denied', async () => {
      const { status, body } = await call(server, 'profile.upsert', { displayName: 'nope' });
      if (status !== 401) {
        throw new Expectation(
          `9: expected 401, got ${status} (${body?.error?.message ?? 'no message'})`,
        );
      }
    });

    await test('10 suspension hides active products without archiving them', async () => {
      await allowedCall(
        admin.client,
        'store.review',
        { storeId: storeA.$id, decision: 'suspend' },
        'suspend A',
      );
      await deniedRead(
        () => anonDatabases.getDocument(DB, 'products', productA.$id),
        'suspended product',
      );

      const afterSuspend = await databases.getDocument(DB, 'products', productA.$id);
      if (afterSuspend.status !== 'active') {
        throw new Expectation(`10: suspension changed status to ${afterSuspend.status}`);
      }

      await allowedCall(
        admin.client,
        'store.review',
        { storeId: storeA.$id, decision: 'approve' },
        'approve A again',
      );
      await anonDatabases.getDocument(DB, 'products', productA.$id);
    });

    await test('11 a seller cannot open a second store', async () => {
      const { status, body } = await call(sellerA.client, 'store.create', {
        name: `Store A2 ${run}`,
        slug: `store-a2-${run}`,
      });
      if (status !== 409) {
        throw new Expectation(
          `11: expected 409, got ${status} (${body?.error?.message ?? 'no message'})`,
        );
      }
    });

    await test('12 suspension hides every page of a store with 101 active products', async () => {
      // One more than a page (100), so a rewrite that stops at the first page leaves one public.
      const total = 101;
      const bulk = [];

      // Written with the server key, but with the function's own `publicDoc` permission set
      // (imported, not copied, so it cannot drift) and the `active` state `product.setStatus`
      // produces: the test measures the suspension rewrite, not 101 extra function executions.
      for (let index = 0; index < total; index += 1) {
        const product = await databases.createDocument(
          DB,
          'products',
          ID.unique(),
          { ...productInput(storeA.$id, category.$id, `Bulk A ${index}`), status: 'active' },
          publicDoc(sellerA.id),
        );
        track('products', product.$id);
        bulk.push(product.$id);
      }

      // Precondition, every one of them: a product that was never public would be "denied"
      // afterwards for the wrong reason, so each read must succeed before the suspension.
      for (const id of bulk) {
        try {
          await anonDatabases.getDocument(DB, 'products', id);
        } catch (err) {
          throw new Expectation(
            `12: ${id} was not public before suspension (${err?.code ?? err?.message ?? err})`,
          );
        }
      }

      await allowedCall(
        admin.client,
        'store.review',
        { storeId: storeA.$id, decision: 'suspend' },
        'suspend A with bulk products',
      );

      for (const id of bulk) {
        await deniedRead(
          () => anonDatabases.getDocument(DB, 'products', id),
          `12: bulk product ${id}`,
        );
      }

      // Suspension must hide, not archive: approving has to bring the same products back.
      for (const id of [bulk[0], bulk[bulk.length - 1]]) {
        const product = await databases.getDocument(DB, 'products', id);
        if (product.status !== 'active') {
          throw new Expectation(`12: suspension changed ${id} status to ${product.status}`);
        }
      }

      await allowedCall(
        admin.client,
        'store.review',
        { storeId: storeA.$id, decision: 'approve' },
        'approve A after bulk suspend',
      );
      await anonDatabases.getDocument(DB, 'products', bulk[bulk.length - 1]);
    });

  } finally {
    for (const [collection, id] of cleanup.documents.reverse()) {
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

  for (const [name, result] of results) console.log(`${result === 'ok' ? 'ok  ' : 'FAIL'} ${name}`);
  const failed = results.filter(([, result]) => result !== 'ok').length;
  console.log(`m1-permissions: ${results.length - failed}/${results.length} passed`);
  process.exitCode = failed === 0 ? 0 : 1;
};

main().catch((err) => {
  console.error(`m1-permissions aborted: ${err?.message ?? err}`);
  process.exitCode = 1;
});

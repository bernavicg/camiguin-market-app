# M1 / M2 Appwrite Deploy Results

Record of the M1 and M2 deploy sequences run against project
`6b1155dc0036000f2be2` (endpoint `https://sgp.cloud.appwrite.io/v1`).
Commands are from `docs/superpowers/plans/2026-12-03-camiguin-market-m1-plan.md`.

---

## 1. Push collections (`appwrite push collections --force`)

- **Status:** PASS (verified by the suites in §4 and §5)
- **Exit code:** not retained — the push ran in an earlier session and its console output was
  not kept in this workspace
- **Key output lines:** none retained; evidence comes from the live project instead
- **Notes:** the collections are live: the M1 suite creates and reads `profiles`, `stores`,
  `categories` and `products` against the deployed function, and `stores.idx_ownerId`
  (unique) is enforced — a seller opening a second store is rejected with
  `409 store_already_exists` (test 11).

---

## 2. Push functions (`appwrite push functions --force`)

- **Status:** PASS (verified by the suites in §4 and §5)
- **Exit code:** not retained (same reason as §1)
- **Key output lines:** none retained
- **Notes:** function `market-api24` is deployed and executing at
  `https://6b1251840026529d315c.appwrite.network`; every §4/§5 assertion runs through it.
  `appwrite.config.json` on this branch is semantically identical to the deployed config
  (the only byte difference is a trailing newline), entrypoint `src/app.js`,
  `ignore: ["node_modules"]`.

---

## 3. Seed categories (`npm run seed:categories`)

- **Status:** PASS (verified indirectly)
- **Exit code:** not retained
- **Key output lines:** none retained
- **Notes:** `categories` are readable anonymously and are asserted by M1 test 7
  ("anonymous can read an active product and categories"), so the seed has run against
  this project. The script skips slugs that already exist, so re-running is safe.

---

## 4. M1 permission suite (`npm run test:m1`)

- **Status:** PASS
- **Exit code:** 0
- **Tests:** 12 pass / 0 fail (expected 12 / 0)
- **Key output lines:**

```
ok   1 anonymous cannot list profiles
ok   2 buyer cannot read another profile
ok   3 buyer cannot create a product
ok   4 seller A cannot update seller B product
ok   5 seller A cannot change own store status
ok   6 buyer cannot read a draft product
ok   7 anonymous can read an active product and categories
ok   8 an approved store is public
ok   9 an API-key execution without a user is denied
ok  10 suspension hides active products without archiving them
ok  11 a seller cannot open a second store
ok  12 suspension hides every page of a store with 101 active products
m1-permissions: 12/12 passed
```

- **Notes:** test 12 confirms all 101 products are denied after suspending the store, while
  the `status` attribute stays `active` (hidden, not archived). The suite was run twice
  (2026-12-04, 03:57 and 07:49 UTC) with the same 12/12 result, so it is re-runnable and
  cleans up after itself.

---

## 5. M2 orders suite (`npm run test:m2`)

- **Status:** PASS
- **Exit code:** 0
- **Tests:** 14 pass / 0 fail
- **Key output lines:**

```
ok   1 buyer can create an order from in-stock products: ok
ok   2 order.create rejects mixed-store items: ok
ok   3 order.create rejects insufficient stock: ok
ok   4 order.create rejects inactive products: ok
ok   5 buyer cannot read another buyer order: ok
ok   6 seller sees only own store orders: ok
ok   7 admin sees all orders: ok
ok   8 invalid status transition rejected: ok
ok   9 seller fulfills order, buyer cannot: ok
ok  10 buyer cancel restores stock: ok
ok  11 delivered order cannot be cancelled: ok
ok  12 pagination over 101 orders and cancel-all restores stock: ok
ok  13 repeated idempotencyKey returns the same order: ok
ok  14 concurrent repeated idempotencyKey takes the duplicate-key fallback: ok
m2-orders: 14/14 passed
```

- **Notes:** test 14 is the concurrent duplicate-key race (unique index
  `idx_buyer_idempotency`) — it retries with a fresh `idempotencyKey` until the fallback is
  exercised, and still ends with one order, one item set and one stock marker.

---

## Unit tests (local, no Appwrite)

- **Command:** `npm run test:unit`
- **Result:** 20 pass, 0 fail (verified 2026-12-04 in this cloud workspace, after the M2
  additions, including the rollback test and the `order.create`/`order.cancel` validation
  cases)

---

## CI

- `.github/workflows/unit-tests.yml` runs `npm ci` and `npm run test:unit` on pushes to
  `main` and `m2-orders-hardening`, and on every pull request. It needs no Appwrite
  credentials.

---

## Overall

- **M1 deploy complete:** YES (function deployed and 12/12 permission tests pass)
- **M2 complete:** YES (14/14 order tests pass, idempotency verified)
- **Blockers / follow-ups:** the `appwrite push` console output itself was not retained, so
  §1–§3 are recorded as PASS by verification rather than by copied logs; there is still no
  frontend (the planned client is the Android app), so there is no site preview; M3
  (payments, delivery routing, reviews, messaging) is not started.
- **Recorded by:** Buffy (agent) / 2026-12-04

# Camiguin Online Market — Backend M1 design

Status: **awaiting owner approval** · Date: 2026-12-03

## Intent

Camiguin Online Market is a local marketplace for Camiguin: buyers browse sellers' products,
sellers run a store, admins approve stores and moderate. The backend comes first so the three
frontends (buyer, seller, admin) are built once against something that already works, instead of
drifting while the data model changes under them.

M1 is the security foundation only: the Appwrite project wired up reproducibly, the first four
collections, the role model, the permission rules, and an automated suite that proves unauthorized
reads and writes **fail**. Anything that needs an order, a message, or an image upload lands later
against a foundation that already has a tested shape.

## M1 scope — what is delivered

1. `appwrite.config.json` in the repo: one database, four collections, attributes, indexes,
   permissions. Pushed with the CLI, not created by hand in the console.
2. Auth: Appwrite email/password sessions. Roles as **server-set user labels**: `buyer`,
   `seller`, `admin`.
3. One Appwrite Function, `market-api`, holding every write (Node runtime, HTTP-triggered).
4. Reads go **directly** from the client SDK, governed by Appwrite document permissions.
5. A permission test suite (`tests/m1-permissions.mjs`, Node + `node-appwrite`) that runs as real
   users and asserts both allowed and denied outcomes, including a spoofed-header test.
6. A short `docs/m1-results.md` recording the test run output.

## Non-goals (deliberately later)

- Orders, cart, checkout, payments, stock decrement — step 3.
- Conversations/messages, tickets/replies, reports, notifications, audit logs — step 4.
- Any R2 upload, routing or the 80% switch policy — step 5.
- Buyer/seller/admin UI, Tailwind design system — step 7.
- Teams and multi-staff stores. M1 stores have exactly **one owner**. Team-based permissions
  arrive when staff roles are needed; the data model leaves room (`stores.ownerId` today,
  a team role later) without a migration of existing documents.
- Seller email invites. M1 sellers are admin-invited/approved manually.

## Anti-goals (what would make this a failure even if it works)

- Any client (browser, app, function caller) holding or needing an Appwrite API key.
- Personal data (profiles) readable by `any`; draft stores or draft products publicly readable.
- A seller able to approve their own store, or change `status` on their own document.
- The same permission rule written three times (config, function, test) and drifting.
- Building a general ACL/roles engine on top of Appwrite before a second role axis is actually
  needed.
- Trusting `x-appwrite-user-id` alone for authorization.

## Constraints and assumptions

- **Appwrite Cloud, existing project.** Region `sgp`; project `6b1155dc0036000f2be2` is in
  `appwrite.config.json` and resolves on the API.
- The CLI push and the test run happen on the owner's machine: this agent workspace has no
  Appwrite credentials and cannot reach the project. The repo holds the config and the tests.
- API key lives in `.env` on the owner's machine (gitignored), never in the repo or the client.
- Node 18+ locally for the test harness.
- **The client is an Android app.** M1 ships no client code; the contract it relies on is the
  JSON request/response above and direct SDK reads, so nothing in M1 depends on the UI.
- Prices are integers in centavos, currency fixed to `PHP` (no floats for money).
- Camiguin municipalities are a fixed enum: Mambajao, Mahinog, Guinsiliban, Sagay, Catarman.

## Approaches considered

**1. Platform-native.** Appwrite Auth + labels + collection/document permissions do all
authorization; no functions in M1.
Trades off: least code and the database enforces everything, but a seller can then update
whatever fields their document allows — including `status` — so they could self-approve a store. With
no function, `x-appwrite-user-id` is never involved, but field-level rules cannot be enforced.

**2. Functions-first.** Every read and write goes through `market-api` with a server API key.
Trades off: one choke point for validation and audit, but every catalogue browse pays function
latency and cold starts, and we re-implement pagination, filtering and indexes Appwrite already
serves.

**3. Hybrid — chosen.** Reads direct through Appwrite document permissions; **all writes** through
`market-api`, which validates the caller from the JWT and then applies field allowlists and status
rules.
Why: it keeps the cheap, high-traffic path native (catalogue, own store, own profile) and puts the
few operations whose fields must not be client-controlled behind one tested door. It matches the
owner's order (permissions and security before features) and gives step 3+ a place to put order and
stock logic without redesigning access.

## Roles and enforcement model

- **Roles are user labels**, set only through the server API (`Users.updateLabels` / console), so a
  user cannot grant themselves `seller` or `admin`. `buyer` is applied by `market-api` on
  `profile.upsert` (first sign-in) — never trusted from the client.
- **Caller identity inside `market-api`** is derived from `x-appwrite-user-jwt` only: build a
  `node-appwrite` client with `setJWT(...)` and call `account.get()`. `x-appwrite-user-id` is logged
  as a hint and **never used for authorization** — Appwrite documents that it can be spoofed.
- **Function execution permission** is `users` (authenticated users only), so anonymous callers
  never reach the code.
- **Function uses the dynamic server key** (`x-appwrite-key`) for its writes, then sets document
  permissions explicitly, so the client-visible permission model always matches `status`.

### Permission matrix

Permission strings below are what `appwrite.config.json` holds; `user:<id>` is set per document from
code.

| Collection | `documentSecurity` | Client create | Client read | Client update | Client delete |
|---|---|---|---|---|---|
| `profiles` | true | ✗ (function) | own only, admins | own only | ✗ |
| `stores` | true | ✗ (function) | `any` when `approved`; owner + admins otherwise | ✗ (function) | ✗ |
| `categories` | false | ✗ | `any` | ✗ | ✗ |
| `products` | true | ✗ (function) | `any` when `active`; owner + admins otherwise | ✗ (function) | ✗ |

All client writes are denied at the collection level (`update`/`delete` granted to nobody), so a
direct SDK write fails even for the owner. Owners change their data through `market-api`.

## Data model (M1 collections)

Database `market`. Collections use explicit IDs; Appwrite's `$createdAt`/`$updatedAt` are the
timestamps (no duplicate fields).

**`profiles`** — one per user.
`userId` string(36) required · `displayName` string(60) required · `phone` string(20) ·
`municipality` enum(Mambajao, Mahinog, Guinsiliban, Sagay, Catarman) · `barangay` string(60) ·
`bio` string(500) · `avatarFileId` string(36).
Indexes: `userId` **unique**.

**`stores`** — one per seller in M1.
`ownerId` string(36) required · `name` string(80) required · `slug` string(80) required ·
`description` string(1000) · `municipality` enum(as above) · `address` string(200) ·
`phone` string(20) · `logoFileId` string(36) · `status` enum(pending, approved, suspended)
required, default `pending` · `reviewedBy` string(36) · `reviewedAt` datetime.
Indexes: `slug` unique · `ownerId` **unique** · `status`. The unique `ownerId` index is the
database-level half of **one store per seller**: `store.create` returns `409 store_already_exists`
for a seller who already owns a store, and the index refuses a second one even under a race.

**`categories`** — fixed lookup, seeded by script.
`name` string(60) required · `slug` string(60) required · `sortOrder` integer required.
Indexes: `slug` unique.

**`products`**
`storeId` string(36) required · `categoryId` string(36) required · `name` string(100) required ·
`description` string(2000) · `priceCentavos` integer required (min 0) ·
`unit` enum(kg, piece, bundle, liter, pack) required · `stock` integer required (min 0) ·
`status` enum(draft, active, archived) required, default `draft` ·
`imageIds` string(36), array, max 6.
Indexes: `storeId` · `categoryId` + `status` · `status`.

Reserved for later steps, IDs fixed now to avoid rename churn: `orders`, `order_items`, `cart`,
`conversations`, `messages`, `tickets`, `ticket_replies`, `reports`, `audit_logs`.

## `market-api` function contract

HTTP-triggered, execute role `users`. Request body:

```json
{ "action": "store.create", "data": { "name": "...", "slug": "..." } }
```

Response: `{ "ok": true, "data": {...} }` or `{ "ok": false, "error": { "code": 403, "message": "..." } }`.
Errors never echo field values that failed validation.

| Action | Who (verified label) | What it does |
|---|---|---|
| `profile.upsert` | any authenticated | Create own profile + set `buyer` label if unlabelled; never touches `seller`/`admin` |
| `store.create` | `seller` | Create one store per seller (`409 store_already_exists`), `pending`, permissions owner+admin only |
| `store.update` | owner | Allowlisted fields only (`status` rejected) |
| `product.create` | owner of an `approved` store | Create `draft` product with owner+admin permissions |
| `product.update` | owner | Allowlisted fields; `status` only via `product.setStatus` |
| `product.setStatus` | owner | `draft↔active↔archived` allowed only while the store is `approved` |
| `store.review` | `admin` | Approve/suspend; rewrites the store **and every page of its active products'** document permissions for the new state (see suspension rule below) |

Validation lives in `lib/validate.js`: per-action field allowlist, required fields, money as a
non-negative integer, enum checks, slug uniqueness, and image count ≤ 6. Status transitions are
checked against the store's state; a client-supplied `status` on create is ignored, not trusted.

**Suspension rule (owner decision):** `store.review` with `suspend` rewrites the store document
and its `active` products to owner + admin read permission, so they leave the marketplace, but
**does not change `status`** — products keep `active`. `store.review` with `approve` restores
`read("any")` on the approved store and its active products, so restoring needs no per-product
edit. A `draft` product stays owner-only throughout.

The rewrite **fails closed**, in a fixed order:

- **Suspend: products first, store second.** If the run fails part-way, the store is still
  `approved` but no product it owns was left public.
- **Approve: store first, products second.** If the run fails part-way, the products stay hidden —
  the failure never publishes anything.
- The product query is ordered by `$id`, so every page is walked deterministically (the update
  changes neither `storeId` nor `status`, so the result set is stable while it runs).

## Test plan (M1 acceptance)

`tests/m1-permissions.mjs`, run with `node --env-file=.env tests/m1-permissions.mjs`. Setup creates
three throwaway users via the server API (buyer, seller A, seller B) plus an admin, signs each in
with `Account.createEmailPasswordSession`, and removes everything afterwards.

| # | Actor | Attempt | Expected |
|---|---|---|---|
| 1 | anonymous | read `profiles` collection | deny |
| 2 | buyer | read another user's profile document | deny |
| 3 | buyer | create a product via `market-api` | deny (not `seller`/store owner) |
| 4 | seller A | update seller B's product via `market-api` | deny |
| 5 | seller A | update own store `status` via `market-api` | deny (not in allowlist) |
| 6 | buyer | read a `draft` product | deny |
| 7 | anonymous | read an `active` product and `categories` | allow |
| 8 | admin | `store.review` approve seller A's store | allow; store then readable by `any` |
| 9 | API-key execution with no user session | `profile.upsert` | deny 401 `unauthenticated` (a unit test covers the spoofed `x-appwrite-user-id` + invalid JWT path) |
| 10 | admin | suspend seller A's store, then anonymous reads its `active` product; then approve again | denied while suspended, product `status` still `active`; readable again after approval |
| 10a | (unit) the active-product query | is ordered by `$id`, so its pages are walked deterministically |
| 11 | seller A (already has a store) | `store.create` a second store | deny `409 store_already_exists` |
| 12 | admin | suspend a store that has 101 `active` products (each first confirmed public), then approve it again | all 101 are denied to anonymous (not just the first page); still `active`; public again after approval |

Tests 9 and 10 are the ones that keep the design honest: 9 proves the function fails closed when
no verified user is present, and 10 proves the suspension rule is reversible without data loss.
Test 9 cannot spoof a header over the wire — Appwrite sets the user headers itself and rejects
`x-appwrite-*` custom headers on a function domain — so spoofing is proven in the unit test
(`resolveCaller` with a spoofed header and no JWT returns `null`).
Acceptance: tests 1–12 pass, the suite is re-runnable without leftovers, and its output is recorded
in `docs/m1-results.md`.

## Rollout

1. Endpoint and project ID are in `appwrite.config.json` (region `sgp`), project ID verified
   against the API.
2. Owner adds `.env` locally (`APPWRITE_ENDPOINT`, `APPWRITE_PROJECT_ID`, `APPWRITE_API_KEY`) and
   confirms `.env` is gitignored.
3. `appwrite push collections` — schema only. The function cannot be pushed before its
   directory and entrypoint exist.
4. Implement `functions/market-api` (tasks 3–4 of the plan), then `appwrite push functions`.
5. `node --env-file=.env tests/m1-permissions.mjs` — run the twelve tests.
6. Record the results; M1 is done when tests 1–12 pass against the real project.

## Decisions settled during the builder read

Gaps a builder would otherwise have to guess, settled here and marked as calls so they can be
checked while reading:

- **Project ID check.** An anonymous GET of `/v1/account` with only the project header returns `401`
  for a real project and `404 project_not_found` for a wrong ID or region — cheap to re-run before
  pushing.
- **Function layout.** `functions/market-api/` with `src/main.js` as the entrypoint, no build
  command, single HTTP route; the action travels in the body, never the path. Runtime and exact
  `appwrite.config.json` function keys are confirmed against the installed CLI on first push.
- **Media fields in M1.** `avatarFileId`, `logoFileId`, `imageIds` stay null until step 5 (R2).
  `market-api` rejects non-null values for them now rather than storing references to nothing.
- **Profile is required before a store.** `store.create` and `product.create` return
  `409 profile_required` if the caller has no profile, so no marketplace document can exist
  without an identity behind it.
- **Slugs.** The caller supplies `slug`; it is validated as lowercase `a-z0-9` with single hyphens.
  The unique index is the source of truth, and a collision returns `409 slug_taken`.
- **Category seeds.** A fixed minimal list in `scripts/seed-categories.mjs` (run by the owner with
  server credentials, not by `market-api`). Appwrite treats attributes as create-only, so the list
  is edited deliberately, not regenerated on every push.
- **Test harness hygiene.** Test users get generated passwords per run, cleanup runs in `finally`,
  and assertions only touch documents created by this run — so the suite can run against the real
  project without disturbing real data.

## Risks and open items

- ~~Endpoint + project ID~~ — settled: `https://sgp.cloud.appwrite.io/v1`, project
  `6b1155dc0036000f2be2`. A wrong ID/region returns `404 project_not_found`; a real one returns
  `401 general_unauthorized_scope` for an anonymous `/v1/account` read, which is the check used.
- Function runtime version (`node-20` expected) and the exact `appwrite.config.json` function keys
  are confirmed at implementation against the installed CLI, not assumed.
- JWT verification depends on `account.get()` accepting a client built with `setJWT`; if it does not
  in this project's Appwrite version, the fallback is verifying the JWT server-side and failing
  closed — still never trusting the header.
- Attribute changes are create-only in Appwrite; changing a type later needs a new attribute and
  backfill, so types are chosen once and deliberately.

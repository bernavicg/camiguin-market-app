# Camiguin Online Market — M1 implementation plan

From: [the M1 design](../specs/2026-12-03-camiguin-market-backend-m1-design.md) (approved).
This is the plan for that design; no decisions are reopened here.

> Note: the `writing-plans` skill isn't installed in this workspace, so this plan was written
> directly against the approved design doc.

## Preconditions

- Owner has pasted the project ID and region (both filled in `appwrite.config.json`, region `sgp`);
  the ID is verified against the API (anonymous `/v1/account` returns 401, not 404).
- Owner has `.env` locally with `APPWRITE_ENDPOINT`, `APPWRITE_PROJECT_ID`, `APPWRITE_API_KEY`,
  and `.env` is gitignored.
- Owner is logged in to the CLI on their machine (`appwrite login`).

## Tasks

Each task ends with a check that must pass before the next one starts.

**1. Config lands.** `appwrite.config.json` exists with `market` database, `profiles`, `stores`,
`categories`, `products` and the `market-api` function entry.
Check: `node -e "JSON.parse(require('fs').readFileSync('appwrite.config.json','utf8'))"` exits 0.
Then `appwrite push collections` (owner machine) and confirm four collections, their attributes and
every index show as available in the console. Any attribute error is fixed in the config, not the
console.

**2. Category seed.** `scripts/seed-categories.mjs` creates the fixed list with server credentials,
skipping slugs that already exist.
Check: run it twice — second run creates nothing and exits 0. Read back one document per slug.

**3. `market-api` identity layer.** `functions/market-api/src/main.js` plus `src/lib/caller.js`:
read `x-appwrite-user-jwt`, build a client with `setJWT`, resolve `account.get()`, return
`401 unauthenticated` when that fails. `x-appwrite-user-id` is logged only.
Check: `node --check` on each file, and a local unit test (`node --test`) for the caller helper with
a missing/invalid JWT.

**4. `market-api` actions.** `profile.upsert`, `store.create`, `store.update`, `product.create`,
`product.update`, `product.setStatus`, `store.review`, with `src/lib/validate.js` holding the per-action
allowlists, `409 profile_required`, `409 store_already_exists`, `409 slug_taken`, and the suspension
rule (store + its `active` products lose `read("any")`, `status` unchanged). Suspension rewrites the
products **before** the store and approval does the reverse, so a failure part-way never leaves a
product public; the product query is ordered by `$id` and paginated with `listAll`.
Check: `node --check` every file; unit tests for each validation rule (required field, bad money,
bad enum, non-allowlisted field, status transition with a suspended store).

**5. Permission tests.** `tests/m1-permissions.mjs` implements tests 1–12 from the design, creates
throwaway users and an admin, and cleans up in `finally`. Test 12 writes 101 products with the server
key, using the function's own `publicDoc` permission set (imported, so it cannot drift) and the
`active` state `product.setStatus` produces. It first proves all 101 are anonymously readable, then
spends its calls checking that suspension hid every one of them, so it is the slow test by design.
Check: `node --check tests/m1-permissions.mjs`.

**5a. Push the function.** Only after the directory, `package.json` and `src/main.js` exist:
`appwrite push functions`. Pushing before that fails, so the collections push in task 1 never
includes `functions`.
Check: the function shows as deployed with execute role `users`.

**6. Run and record.** `node --env-file=.env tests/m1-permissions.mjs` against the real project,
twice (proving re-runnability), and record the output in `docs/m1-results.md`.
Check: tests 1–12 pass in both runs; no leftover documents or users.

**7. Review.** Once M1 code exists, run the `review` skill with the design doc as the spec source and
the last pre-M1 commit as the fixed point. Fix findings that are real; rerun the affected tests.

## Notes and edges

- `status` on `stores`/`products` is `required` with no `default`, because Appwrite rejects a default
  on required attributes. `market-api` sets it explicitly on create.
- Attributes are create-only in Appwrite: a type change needs a new attribute + backfill. Types here are
  chosen once, deliberately.
- Removing an attribute from the config can delete it on push. Add, don't rename, within M1.
- `runtime: "node-20"` and the function's `specification` names are confirmed on the first push; if
  the CLI rejects them, take the runtime string from the console's runtime list and update the config.
- `stores.idx_ownerId` changed from `key` to `unique`. If a project already has that index as `key`
  and the push refuses to change its type, delete that one index in the console and push again.
- `functions push` needs the function directory to exist with an entrypoint before the push.

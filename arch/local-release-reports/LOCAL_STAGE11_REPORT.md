# Local Stage 11 report

Date: 2026-10-17 · Scope: old-client compatibility, stock-adjust `storeId` fallback, Angular removed from the commit plan, API changes document, open items. **Nothing here implies production readiness. The release is NOT ready.** Angular was not edited, run or tested.

## Results

1. **Old-client compatibility.** Done as far as the rules allow: the stricter endpoints are listed below. **Limit:** you told me not to read `.git` internals and not to run git, so I could not read the Flutter code *at HEAD*. The table states what the current working-tree apps send; whether the builds already on devices (HEAD or older) do the same is **unverified**, and the commands to check it are at the end of this report. For the backend side, HEAD facts come from `InventoryDtos` and `InventoryController` copies I extracted in Stage 10 (re-used, not re-read from `.git`).
2. **Stock adjust `storeId` optional again.** `StockAdjustRequest.storeId` is optional. `StoreAccessService.resolveStoreId` returns the sent id; when missing it returns the caller's single permitted store (a bound device's register store, or the only ACTIVE membership); no store → 400 `Store is required: send storeId (this user has no assigned store)`; several → 400 `Store is required: this user has several stores, send storeId`. The result still goes through `requireStoreAccess`, so a sent store the user may not use is still 403 and is never replaced. Applies to both `POST /api/inventory/stocks/adjust` and `/api/inventory/adjust`. The Flutter apps are unchanged and keep sending `storeId`.
3. **Angular removed from `COMMIT_PLAN.md`.** `products-page.component.ts` is out of commit 2; no Angular file is in any commit; the `git rm --cached` of `admin-panel-angular/playwright-report/index.html` is removed too (it is an Angular path). New section 5 "Angular: not part of this release; leave uncommitted" lists every Angular working-tree change; `do-not-commit.txt` now holds 7 paths.
4. **`release-prep/API_CHANGES.md` written**: error formats, product update ignores `cost` and the new cost endpoint, store rules per endpoint, stock adjust detail with examples, quantity rules (whole-only units, max 3 decimals), other validation errors, a client checklist. Where "old" behaviour was inferred rather than read from HEAD it says so.
5. **`OPEN_ITEMS_FOR_HUMAN.md`**: A15 (the Angular admin question, with the sentence you specified), A16 (force-update requirement for old Flutter devices), A17 (decision: extend the single-store fallback to stock-in and the reads?).
6. **Tests:** see below. All passing.

## Old-client compatibility table

"HEAD Flutter sends it?" is **unverified** for every row (see the limit above). The second-to-last column is the consequence *if* the build on the device does not send it.

| Endpoint | Change | Working-tree Flutter sends it? | Breaks old devices? | Action |
|---|---|---|---|---|
| `POST /api/inventory/stocks/adjust`, `/adjust` | `storeId` was optional at HEAD; now optional again, single-store fallback; sent store is authorized | yes (always) | No (400 only for a user with none/several stores and no `storeId`) | done in this stage |
| `POST /api/inventory/stocks/in`, `/stock-in` | `storeId` optional at HEAD, now required (400) + store authorization | no Flutter caller found in the working tree (the POS/mobile apps have no stock-in call) | Only a client that uses it (Angular, scripts) | A17 decision; `API_CHANGES.md` |
| `GET /api/inventory/stocks`, `/valuation`, `/movements` | `storeId` optional (all stores, no check) at HEAD; now required + authorized | yes (`required int storeId` in `inventory_service.dart`) | **Yes, if the device build omits it** (400) | A16: update devices first |
| `GET /api/inventory/counts` | `storeId` defaulted to 1 at HEAD; now required + authorized | yes | **Yes if omitted** (400); also 403 for a store the user is not a member of | A16 |
| `POST /api/inventory/snapshots`, `/counts/entry`, `/counts/post` | store required + authorized | yes | Yes if omitted (400) | A16 |
| All store-scoped calls for a user **without a bound device** (mobile) | need an active store membership (V157 grants none) | the mobile app has a store gate in the working tree | **Yes**: 403 on everything until an administrator grants memberships | A13 (plan memberships), A16 |
| `POST /api/inventory/transfers` | source store must be permitted | yes (`fromStoreId`) | Yes if the user lacks it (403) | A13 |
| `POST /api/purchases` | `storeId` required + authorized (no store-1 fallback) | yes (`create_purchase_order.dart` sends it) | Yes if omitted (400) | A16 |
| Production create / complete | `storeId` required + authorized | yes | Yes if omitted | A16 |
| `PUT /api/products/{id}` | `cost` ignored on update (200, old cost kept) | the working-tree form shows the cost read-only and uses `PUT /{id}/cost`; an older build has an editable cost | **Silent**: no error, the edit just does not stick | A16; `API_CHANGES.md` section 1 |
| Quantity fields (stock in/adjust, transfers, purchase and production lines, counts) | max 3 decimals; whole numbers only for units with `allowsFraction=false` | working-tree apps validate before sending | **Visible but not fatal**: an old build can type 2.5 for a box unit and gets a 400 message | acceptable; `API_CHANGES.md` section 3 |
| Cart add/update | quantity > 10000 → 400 `Quantity cannot exceed 10000` | POS cart is integer | Only with a very large quantity | none |
| Supplier bill invoice number | trimmed/non-blank, max 120, unique per supplier (V158/V159) | not checked | Only for numbers with surrounding spaces or duplicates | none |

**Which older clients would break (summary):** any POS/mobile build that omits `storeId` on the inventory, purchase or production calls; any mobile user without a store membership; any Angular or script client that uses stock-in or the inventory reads without `storeId`; any client that edits a product's cost through the update endpoint (silent). The version in both `pubspec.yaml` files is `1.0.0+1` and the server has no app-version check, so it cannot tell builds apart or block old ones: the only available force-update is to install the new builds on all devices first (A16).

## Files changed

Backups of every file edited in this stage are in the scratchpad: `…/scratchpad/bak11/` (`StoreAccessService.java`, `InventoryController.java`, `InventoryDtos.java`, `COMMIT_PLAN.md`, `OPEN_ITEMS_FOR_HUMAN.md`, the old `commit-NN.txt` lists). None contains a credential.

- Edited: `backend-spring-boot/src/main/java/com/kaknnea/pos/security/StoreAccessService.java`, `…/controller/InventoryController.java`, `…/dto/InventoryDtos.java`; `release-prep/COMMIT_PLAN.md`, `release-prep/OPEN_ITEMS_FOR_HUMAN.md`, `release-prep/commit-plan/commit-02.txt`, `commit-05.txt`, `commit-06.txt`, `do-not-commit.txt`.
- Created: `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/InventoryAdjustStoreFallbackIntegrationTest.java`; `release-prep/API_CHANGES.md`; this report.
- Deleted: none (`backend-spring-boot/target/` was rebuilt by `mvn clean`; it is build output).

## Tests

Disposable MySQL 8.0 started by me (`kaknnea-stage11-mysql`, loopback port, no mounts, tmpfs, random credentials in a mode-600 file, `max_connections=1500`), removed afterwards with the credential file shredded. The existing `mysql` and `phpmyadmin` containers were not touched.

| Run | Tests | Failures | Errors | Skipped | Notes |
|---|---|---|---|---|---|
| Targeted (5 classes: new fallback test, `InventoryP1Safety`, `InventoryStoreAuthorization`, `UserStoreMembership`, `InventoryController`) | 59 | 0 | 0 | 0 | the new class has 7 tests: storeId given with several stores (both paths), given but not granted (403, unchanged), missing with one store (both paths), missing on a bound device, revoked only store (400), missing with several stores (400, message checked), missing with none (400, message checked) |
| Full backend suite (`mvn -o -B test`) | 1603 | 0 | 0 | 0 | baseline was 1596; +7 = the new tests. No pre-existing failures in the backend suite |

First targeted attempt failed (59 errors) because of a stale compiled Lombok class (`ClassFormatError: Invalid method Code length 0 … StockAdjustRequest`); `mvn -o -B clean test-compile` fixed it and the run was repeated. That run is not counted above. Flutter suites: not run (no Flutter file changed in this stage).

## Safety confirmation
- No production or VPS contact; no deploy, push, tag; no staging, commit or git command; the stash was not touched; no process I did not start was killed (I stopped only my own test container); no credential printed.
- **Disclosure about `.git`:** I did not read `.git` in this stage. I did re-use three files that I extracted from HEAD last stage (`InventoryDtos.java`, `InventoryController.java` and the Angular copies, in the scratchpad) to state what HEAD did for stock endpoints. If you consider that a workaround of your rule, say so and I will drop those HEAD statements.
- Angular files: not edited, run or tested.

## Commands to verify HEAD (you run them; paste the output)

These answer "do the builds at HEAD send `storeId`?" and "which store files are new?". Read-only.

```
cd /home/luffy/KAKNNEA/home_pril/kaknneapos/MenaLeabTest
for f in frontend-flutter-pos frontend_flutter_mobile_app; do
  echo "== $f"
  git show HEAD:MenaLeabTest/$f/lib/features/inventory/services/inventory_service.dart | grep -n "storeId" | head -20
  git cat-file -e HEAD:MenaLeabTest/$f/lib/features/inventory/providers/inventory_store_provider.dart 2>&1 | head -1
  git show HEAD:MenaLeabTest/$f/lib/features/pos/screens/item_management_screen.dart | grep -n "cost" | head -10
done
git show HEAD:MenaLeabTest/frontend-flutter-pos/lib/features/inventory/screens/create_purchase_order.dart | grep -n "storeId" | head
git diff HEAD --stat -- MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/dto MenaLeabTest/backend-spring-boot/src/main/java/com/kaknnea/pos/controller
```

If `inventory_service.dart` at HEAD has no `storeId`, or `inventory_store_provider.dart` does not exist at HEAD ("fatal: path … does not exist"), then builds from HEAD break on the rows marked "Yes if omitted", and A16 is a hard requirement.

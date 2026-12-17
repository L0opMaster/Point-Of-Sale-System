# Multi-store Step 2 — remove the hardcoded store 1 (purchasing, returns, initial stock)

Decisions applied: `MULTISTORE_DECISIONS.md` (D2 device fixed to its register's store, D4 AUDIT first, D9 permissions unchanged in this step).
No git command was run. No production/VPS, no existing database: the tests ran on a disposable MySQL container that is now removed.

## 1. Verdict

Done and verified for the four requested areas. Purchase orders, RFQ → PO conversion, purchase returns and the opening stock of a new product (and of sample products) now go to an explicit or resolved store; nothing picks store 1, "the first store" or creates "Main Store" any more. A store the caller may not use is logged in AUDIT mode and refused (403) in ENFORCE mode. PO and return lists are scoped to the caller's stores. Both apps send the current store on these screens and show its name.

One behaviour change you need to know about (decision 1 below): a caller with no bound device and no store membership can no longer create a PO / return / opening stock without naming a store — they get a 400 ("Store is required … this user has no assigned store"). Before, that silently went to store 1.

## 2. What changed (file:line before → now)

| Before | Now |
|---|---|
| `ProductService.java:740-748` `resolvePrimaryStore()`: `findById(1L)`, else first store, else **creates "Main Store"** | Removed. `create()` resolves the store with `StoreScopeGuard.resolveForWrite(request.storeId, "initial stock")` — sent store, else device→register→store, else the caller's single permitted store, else 400. Only when there is opening stock (tracked product, quantity > 0); a product without opening stock needs no store. New optional `storeId` on `ProductDtos.ProductRequest`. |
| `ProductService.java:282-283, :757, :767` initial stock row + movement used `resolvePrimaryStore()` | `ensureStockItem(product, qty, store)` / `recordInitialStockMovement(product, qty, store)` take the resolved store. |
| `ProductService.java:588` sample products stocked in store 1 | `seedSampleProducts` resolves the caller's store the first time a sample item needs stock (400 when none). |
| `PurchasingWorkflowService.java:801` PO: `resolveStore(request.getStoreId(), 1L)` | `resolveStore(sent store, else (edit) the order's own store, else caller's store)`; 400 when none/several. |
| `PurchasingWorkflowService.java:249` RFQ → PO: `resolveStore(null, 1L)` | RFQ's own store, else the caller's store; 400 when none/several. |
| `PurchasingWorkflowService.java:744` return: fallback `1L` | sent store, else the goods receipt's store, else the caller's store; 400 otherwise. |
| `PurchasingWorkflowService.java:850` + `:1290-1293` `resolveStore` = plain `findById`, never authorized | `resolveStore(storeId, what)` → `StoreScopeGuard.resolveForWrite`: authorizes the store (AUDIT: log `STORE_SCOPE_VIOLATION` and allow; ENFORCE: durable log + 403). The `fallbackStoreId` parameter is gone. |
| `listPurchaseOrders()` / `listPurchaseOrdersPage()` / `listPurchaseReturns()` = `findAll()` (every store) | Take an optional `storeId` (new query param on `GET /api/purchase-orders` and `/api/purchase-returns`). ENFORCE: only the caller's stores; AUDIT: everything returned and the number of other-store rows logged; OWNER / all-stores callers see everything with no log. Filtering to a store the caller may not use: 403 in ENFORCE, logged in AUDIT. |
| POS `create_purchase_order.dart`: free store dropdown (default empty → store 1 on the server) | Wrapped in `InventoryStoreGate`; shows the device's store name read-only (`po-store`), always sends it; an unbound device sees the existing "assign this device to a register" message and nothing is sent. |
| POS / mobile new-product form: initial stock sent with no store | Sends `storeId` (POS: device store; mobile: the store chosen in the app) and shows "Store: <name>" under Initial Stock. Blocked with the existing "no store" message when stock > 0 and no store is known. |
| Mobile `create_purchase_order.dart` | Unchanged: it already sent the selected membership store (dropdown shows the store name). |

New code: `service/StoreScopeGuard.java` (resolve / authorize / list scope), `PolicyGate.Rule.STORE_SCOPE_VIOLATION` + `PolicyGate.logViolationDurably` (so an ENFORCE refusal's log row survives the rollback), `StoreAccessService.canUseStore` (non-throwing check; a swallowed exception from the transactional `requireStoreAccess` would have marked the surrounding transaction rollback-only).
No migration was needed: `permission_violations.rule` is `VARCHAR(60)`, `store_id` is already there.

## 3. No code path picks store 1 by default (grep, `backend-spring-boot/src/main/java`)

```
(findById|getReferenceById|getById)(1L)      → no matches
",  1L)" fallbacks                            → no matches
resolvePrimaryStore | "Main Store"            → no matches
storeRepository.findAll() .stream().findFirst / stores.get(0) →
  InventoryStoreResolver.java:38   only when exactly ONE store exists, else error (unchanged, guarded)
  ShiftService.java:585            only when exactly ONE store exists, else 400 (unchanged, guarded)
  MeController.java:56             defaultStoreId = first membership (a hint to the client; unchanged)
```
The last three are the single-store compatibility rules from the audit; they are not in this step's scope and never choose among several stores. The same check is a test (`theSources_haveNoStoreOneFallback`).

## 4. Single-store behaviour (proved how)

* A caller who is a member of exactly one store (or whose device is bound to one) and sends no store gets that store, with no log: `poWithNoStore_usesTheCallersSingleStore_notStoreOne`, `returnWithNoStore_usesTheCallersSingleStore`, `rfqWithoutAStore_convertsIntoTheCallersStore`, `initialStock_landsInTheCallersStore_notStoreOne`, `poForOwnStore_isNotLogged`. These run in a database that has several stores, so they prove the resolution rule (and that it picks the caller's store, not store 1), which is exactly what a one-store shop has.
* The existing suites around these areas pass unchanged: `PurchasingWorkflowIntegrationTest`, `GoodsReceipt*`, `SupplierInvoice*`, `ProductCostProtection*`, `InventoryEntryPointScaleIntegrationTest` (creates a product with initial stock as a one-store member), `StoreFallbackAllEndpointsIntegrationTest`. Full backend suite: see §5.
* Not proved: a database that contains literally one store row (the test database always has other stores). A one-store shop whose users have **no membership and no bound device** gets the 400 described above (decision 1).

## 5. Test results

Write-failing-tests-first (backend): `MultiStoreStep2PurchasingIntegrationTest` was written before any production change. Run against the original sources (restored from the backups into a scratch copy): **28 run, 24 failed, 4 passed** (the 4 that passed: `aProductWithoutInitialStock_needsNoStore`, `poForOwnStore_isNotLogged`, `rfqWithAStore_convertsIntoThatStore` are behaviours that must not change; `returnWithNoStore_severalOrNone_is400_andStockIsUntouched` passed by accident because store id 1 does not exist in the test database, so the old fallback ended in "Store not found"). On the finished code: 28/28.

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend, baseline before any change | 1767 | 1767 | 0 | 0 | disposable MySQL 8.0, ~10 min |
| Backend, new class `MultiStoreStep2PurchasingIntegrationTest` | 28 | 28 | 0 | 0 | two stores, device→register→store, AUDIT/ENFORCE, lists, initial stock, sample seed, source grep |
| Backend, full suite after the change | 1795 | 1795 | 0 | 0 | = 1767 + 28 |
| POS Flutter (all tests except `test/tools/`) | 1693 | 1687 | 6 | 0 | the 6 known pre-existing failures only: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (compile error in the test's `LocalHeldService`), `settings_modules_screen_test`. `test/tools/render_receipt_png_test` (hangs headless, known) was not run. |
| Mobile Flutter | 478 | 478 | 0 | 0 | 477 before + 1 new |

POS notes: my first POS full run had 7 failures — the 6 known plus `purchasable_product_test` (the purchase-order form now needs the device store); I fixed that test and re-ran: only the 6 known remain. New/changed Flutter tests: `quantity_input_purchase_order_test` (order is sent with the device store; store shown read-only, no store picker; unbound device sends nothing), `product_opening_store_test` in both apps (opening stock carries `storeId` when a store is chosen, none otherwise).

Isolation proof: container `kaknnea-multistore-mysql` (image `mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, published only on `127.0.0.1:38264`, random credentials in a mode-600 file that was never printed); tests ran with `TEST_DB_HOST=127.0.0.1`, `TEST_DB_PORT=38264` (not 3306/3310) and the only `kaknnea*` database in it was `kaknnea_pos_test`. The existing `mysql` (3306) and `phpmyadmin` containers were not touched. Afterwards the container was removed and the credentials file shredded.

## 6. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step2/`, list in `.../FILES.txt`)

New: `backend-spring-boot/src/main/java/com/kaknnea/pos/service/StoreScopeGuard.java`; tests `backend-spring-boot/src/test/java/com/kaknnea/pos/controller/MultiStoreStep2PurchasingIntegrationTest.java`, `frontend-flutter-pos/test/product_opening_store_test.dart`, `frontend_flutter_mobile_app/test/product_opening_store_test.dart`; reports `MULTISTORE_DECISIONS.md`, `MULTISTORE_STEP2_REPORT.md`.

Modified (★ = the roles release also changed it, per `roles-holding/MANIFEST.txt`):
`service/ProductService.java` ★, `service/PurchasingWorkflowService.java`, `service/PolicyGate.java` ★ (new in roles), `controller/PurchaseOrderController.java` ★, `controller/PurchaseReturnController.java` ★, `dto/ProductDtos.java`, `security/StoreAccessService.java`; POS: `lib/features/pos/models/product_models.dart`, `lib/features/pos/screens/item_management_screen.dart` ★, `lib/features/inventory/screens/create_purchase_order.dart`, tests `quantity_input_purchase_order_test.dart`, `purchasable_product_test.dart`; mobile: `lib/features/pos/models/product_models.dart`, `lib/features/pos/screens/item_management_screen.dart`.

## 7. Disclosures

* The Flutter tests were written after the Flutter code (only the backend tests were written first and shown failing).
* The "roles also changed" column comes from the roles-holding manifest (dated at roles 2B.2); I did not run git, so a roles change made after that manifest would not show.
* Other lists and writes that are still not store-scoped (goods receipts list, RFQ list, legacy `GET /api/purchases`, supplier invoices, held tickets, reports…) are Step 3+ work and were not touched. Receiving a goods receipt still refuses another store with a hard 403 in both modes (unchanged).
* Rows with no store (legacy RFQs / purchases) are shown to everyone in list scope; PO and return rows always have a store.
* No purchase-return screen exists in either app, so there was nothing to change there; the endpoint is covered by backend tests.
* `flutter analyze` on the changed files shows only pre-existing infos/warnings; no errors.
* The sample-product seed (`POST /api/products/seed-samples`) now needs a resolvable store only for the PRODUCTION sample set (the only one with opening stock).
* While waiting for the baseline I started two shell wait-loops that matched themselves; I killed those two (my own) processes.

## 8. Decisions for you

1. Single-store shops with users that have **no store membership and no bound device** (nothing is backfilled yet): they now get a 400 when creating a PO, return or opening stock without a store. Choose: (a) keep it strict and backfill memberships first (my recommendation, matches decision 4); or (b) allow "the only store that exists" as a logged fallback in AUDIT mode, the way shift-open already does.
2. A POS device with no register can no longer save a purchase order (it shows the "assign this device to a register" message). OK, or should an unbound POS be allowed to pick a store it is a member of?
3. Should OWNER / all-stores users get a store picker on the POS purchase-order screen later (decision 2 says they may switch the *view* on mobile and in reports only)?

## 9. My next steps (not started — stopped as instructed)

Step 3 as audited: authorize and default the read scope of reports, receipts, shift lists and the remaining purchasing lists using `StoreScopeGuard.listScope` (the same AUDIT/ENFORCE pattern); then held tickets and tables/reservations (new `store_id` migrations, next free version V176).

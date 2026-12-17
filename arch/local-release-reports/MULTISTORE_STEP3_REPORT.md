# Multi-store Step 3 — one store-resolution order (Part A) and the read side scoped (Part B)

Decisions: `MULTISTORE_DECISIONS.md` (rules 10 and 11 added). No git command, no production, no existing database: tests ran on a disposable MySQL container, now removed.

## 1. Verdict

Part A and Part B are implemented and verified by tests. A one-store shop keeps working with no memberships; with two or more stores nothing is guessed. Receipts/sales, shifts, the remaining purchasing lists and the store-bearing reports are scoped with the AUDIT/ENFORCE setting (default AUDIT = log, don't block). Finance reports cannot be scoped yet (no store column). Gaps in the apps are listed in §8.

## 2. Part A — the resolution order

`StoreAccessService.resolve(sent)` (one place):
1. the store **sent** (then checked: AUDIT logs and allows a store the caller may not use, ENFORCE 403);
2. the **bound device's** store (device → register → store) and
3. the user's **single permitted store** (both come from `permittedStoreIds()` with one element);
4. the **only store in the database** (exactly one `stores` row; the table has no "active" flag) → used without a membership and logged as `STORE_FALLBACK_ONLY_STORE` (mode `NOTICE`, in `permission_violations`; no migration needed);
5. otherwise 400 "Store is required: choose a store …". Several permitted stores → 400 too. Never store 1, never "the first store".

Used by: `StoreScopeGuard.resolveForWrite` (PO, RFQ → PO, return, opening stock, sample products — Step 2 paths), `StoreAccessService.requireStoreAccessOrDefault` (inventory stock/counts/valuation/adjust, snapshots, production, legacy purchase create), `StockTransferService` (source store), and the read-side defaults below (`usableStoreIds`, `canUseStore`). `UserStoreService.listMine` (`GET /api/users/me/stores`, `/api/auth/me`) follows the same rule so the apps see the same store: memberships; in a one-store database with none, that store; **an OWNER lists every store** (so the owner's app can offer a picker — this reverses an earlier test comment "roles do not list stores", see decision 3).

An owner on a device **not bound to a register** may use any store; a bound device is fixed to its register's store (decision 2). `requireStoreAccess` itself (explicit store, hard 403) is unchanged.

Pickers (apps): shown only when the user may use several stores and no device store applies; default = device store, else the last used store (kept per user on the device).
* **POS:** `inventoryStoreProvider` now falls back to the user's own stores when the device has none: one store → used, several → `InventoryStorePick` (picker in `InventoryStoreGate`, and `StorePickerField` under Initial Stock of a new product); a bound device never asks. New strings `storePickerTitle/Message` (EN + KM).
* **Mobile:** the existing store context already auto-selects a single store and asks for several; added "last used store per user" and `StorePickerField` in the new-product form.

## 3. Part B — endpoints scoped

Rule (AUDIT / ENFORCE), same pattern as Step 2: a store the caller may not use → AUDIT: allowed + logged (`STORE_SCOPE_VIOLATION`, written in its own transaction); ENFORCE: 403. Lists default to the caller's store(s): AUDIT returns everything and logs how many other-store rows; ENFORCE narrows. OWNER / a member of every store sees all and may pass `storeId`. In a one-store database nothing is narrowed or refused (rows with no store stay visible).

| Endpoint | Before | After |
|---|---|---|
| `GET /api/pos/sales/{id}`, `/{id}/receipt`, `/{id}/invoice.pdf`, `POST /{id}/email`, `/bill/{n}`, `/combined-bill/{n}` | any `POS_SALE` caller read any sale | the sale's store (its shift's store) is checked; AUDIT log, ENFORCE 403; a sale with no shift is not checked |
| `GET /api/pos/sales` (receipt list) | all rows (legacy rule hid other stores from non-`REPORTS_VIEW` users) | + optional `storeId`; default = caller's store; legacy rule kept; a manager with `REPORTS_VIEW` and no store assigned yet still sees all (as before memberships, an existing test) |
| `GET /api/shifts`, `/api/shifts/history`, `/api/shifts/pending-approval` | `findAll()` | scoped + optional `storeId` |
| `GET /api/goods-receipts`, `/api/purchase-rfqs`, `/api/purchases`, `/api/supplier-invoices` (list and paged) | all rows | scoped + optional `storeId` (rows with no store kept) |
| Reports with a store: `/daily` (+`.csv`, `top-products.csv`, `cashiers.csv`), `/sales`, `/sales-summary`, `/purchase-summary`, `/payment-in-out`, `/cogs`, `/stock-movements` | optional unauthorized `storeId`, default = all | sent store authorized; default = caller's store; all stores only for OWNER / all-stores callers; `/daily` already has the per-store breakdown |
| Reports that had no store parameter but sales-based: `/sales-by-item`, `/sales-by-modifier`, `/discounts`, `/tax-report`, `/tax`, `/monthly`, `/top-products`, `/payment-mix`, `/cashier-performance`, `/category-performance` | everything | now accept and authorize `storeId`; default = caller's store (done once per request by `ReportStoreScopeConfig` → `ReportStoreScope`, read by the shared sales queries) |
| `GET /api/reports/shift-summary` | any shift | the shift's store is checked (AUDIT/ENFORCE) |
| `GET /api/reports/inventory-valuation` | already scoped (Step 1/earlier) | unchanged |

A caller with several stores and no `storeId` on a report: AUDIT → everything + logged; ENFORCE → 400 "choose a store" (403 if they have none). The CSV exports ignore a sent `storeId` (as before) but are scoped by the caller's own store. A caller without `PERM_REPORTS_VIEW` still gets 403 from the permission check first.

## 4. Reports that can't be scoped yet (no store in their data)

`/expense`, `/profit-loss`, `/income`, `/gross-profit`, `/purchase-cost`, `/payables` (supplier payments have no store; invoices have a nullable one), `/audit-trail`, `/audit-category`, `/login-history`, `/stock-adjustments-audit`, `/stock-count-variance`, `/cash-adjustments`, `/daily-z-report.pdf`, owner reports, finance summaries (`/api/finance/*`). Expenses, other income, payroll, employee and customer-credit tables have no `store_id` (Step 1 audit); a store tag on them is the planned later step (decisions 3 and 7). Stock-adjustment/count audits and cash adjustments could be scoped through their stock rows / shift later.

## 5. Single-store behaviour (proved how)

* `StoreResolutionOrderTest` (9, no Spring): a one-store database + a user with no membership and no device → the only store, logged; two stores + the same user → 400 "choose a store"; sent store first; bound device; single membership; several memberships → 400; zero stores → 400; one-store database makes `hasAllStoresAccess` true.
* `StoreScopeGuardTest` (9): in a one-store database reports and lists are never narrowed — an app that always sends the store changes nothing, rows with no store (sales made without a shift) stay in; a sent unknown store on a list is 400; with several stores a one-store caller gets their store by default, owners get all, several-store callers are logged (AUDIT) or told to choose (ENFORCE).
* Existing suites for sales, reports (incl. `DailyReportIntegrationTest`), shifts, purchasing, inventory pass unchanged except the three updates in §6.
* Not proved: a database with literally one row in `stores` through HTTP (the shared test database always holds other stores), so the one-store end-to-end path is covered by the unit tests above and the pre-existing suites.

## 6. Tests

Written first (backend): `MultiStoreStep3ReadScopeIntegrationTest` was run against the pre-Step-3 sources (restored from the backups into a scratch copy): **21 run, 18 failed**; on the finished code 21/21. The Flutter tests were written after the Flutter code.

Existing tests I had to change (each because the behaviour changed on purpose):
* `AuthRevocationAndRolesIntegrationTest.meReturnsTheCurrentRolesPermissionsAndStores` — a user with no membership now gets the only store when the database has exactly one.
* `UserStoreMembershipIntegrationTest.myStoresIsEmptyWhenNothingWasGranted…` — an OWNER now lists every store.
* `MultiStoreStep2PurchasingIntegrationTest` — violation records are now written in their own transaction, so the helper reads them that way.
* Mobile `store_context_test` (same user signing back in now gets their own last used store; another account still inherits nothing), `store_gate_test` (prefs reset per test); POS `inventory_store_context_test` (an unbound device whose user has no stores is still "unbound": the user's stores are faked empty).

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 2) | 1795 | 1795 | 0 | 0 | |
| Backend new: `MultiStoreStep3ReadScopeIntegrationTest` | 21 | 21 | 0 | 0 | red 18/21 on old code |
| Backend new: `StoreResolutionOrderTest` + `StoreScopeGuardTest` | 18 | 18 | 0 | 0 | |
| Backend full, after Step 3 | 1834 | 1834 | 0 | 0 | = 1795 + 39. A first full run found 9 failures of mine (4 unit tests built `ReportService` by hand, 3 `DailyReport` cases, the receipt-list manager rule, `/me`); all fixed and re-run |
| POS Flutter (all except `test/tools/`) | 1702 | 1696 | 6 | 0 | only the 6 known: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (test compile error), `settings_modules_screen_test`; `render_receipt_png_test` tool not run (hangs headless) |
| Mobile Flutter | 484 | 484 | 0 | 0 | |

Isolation: container `kaknnea-multistore-mysql` (`mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, only `127.0.0.1:38911`, random credentials in a mode-600 file never printed); tests used `127.0.0.1:38911` (not 3306/3310); the only `kaknnea*` database in it was `kaknnea_pos_test`; the existing `mysql` / `phpmyadmin` / `kaknnea-paging-test-mysql` containers were not touched; container removed, credentials file shredded.

## 7. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step3/`, list in `FILES.txt`; ★ = roles also changed it)

New — backend: `service/ReportStoreScope.java`, `config/ReportStoreScopeConfig.java`; tests `MultiStoreStep3ReadScopeIntegrationTest`, `StoreResolutionOrderTest`, `StoreScopeGuardTest`. POS: `core/models/permitted_store.dart`, `core/providers/my_stores_provider.dart`, `core/services/store_scoped_reads.dart`, `features/inventory/widgets/{current_store_line,store_picker_field}.dart`, tests `store_fallback_picker_test`, `store_scoped_reads_test`. Mobile: `core/services/store_scoped_reads.dart`, `core/widgets/{current_store_line,store_picker_field}.dart`, tests `store_picker_field_test`, `store_scoped_reads_test`. Report: this file.

Modified — backend: `GoodsReceiptController`★, `PurchaseController`, `PurchaseRfqController`★, `ReportController`★ (backed up; not changed in the end), `SaleController`★, `ShiftController`★, `SupplierInvoiceController`★, `StoreAccessService`, `FinancialReportService`, `PolicyGate`★, `PurchaseService`, `PurchasingWorkflowService`, `ReportService`, `SaleService`★, `ShiftService`★, `StoreScopeGuard`, `UserStoreService`; tests `AuthRevocationAndRolesIntegrationTest`★, `MultiStoreStep2PurchasingIntegrationTest`, `UserStoreMembershipIntegrationTest`★. POS: `device_register_provider`, `api_service`★, `inventory_store_provider`, `inventory_store_gate`, `purchase_orders_screen`, `item_management_screen`★, `reports_hub_screen`★, `l10n/app_en.arb`★, `app_km.arb`★, `l10n/generated/*` (3)★, test `inventory_store_context_test`. Mobile: `store_context_provider`, `api_service`★, `purchase_orders_screen`, `item_management_screen`, `shift_history_screen`, `reports_hub_screen`★, tests `store_context_test`, `store_gate_test`. Docs: `MULTISTORE_DECISIONS.md`.
(★ comes from `roles-holding/MANIFEST.txt`; I ran no git.)

## 8. Disclosures

* **Apps send the store through one interceptor per app** (`StoreScopedReads`): GETs of the scoped lists and reports get `storeId` from the device's register store, else the store picked/selected. Screens that already pass their own `storeId` keep it.
* **Store name shown** on: purchase-order screens (both apps), reports hub (both), mobile shift history, inventory screens (existing banner), new-product form (Step 2). **Not shown / not changed:** a receipts list screen and a POS shift-history screen (none found calling these lists with their own banner); the POS reports and receipt screens have no store picker (a POS with no register and several stores can pick only on inventory/purchasing/new-product screens, otherwise ENFORCE would answer "choose a store"); mobile reports use the store chosen elsewhere in the app (or remembered).
* The receipts list keeps the roles-release rule that a `REPORTS_VIEW` manager with no store assigned sees every store's receipts (existing test); managers with no store assigned are blocked from store-scoped reports in ENFORCE only.
* `GET /api/users/me/stores` for an OWNER now returns every store (decision 3 below).
* Rows with no store (legacy RFQs, purchases, supplier invoices, sales without a shift) are shown to everyone in lists and are not part of a store's report once a store filter is active (a one-store database is never filtered).
* Goods receipt *posting*, PO/return writes and explicit-store inventory calls keep their Step 2 / earlier behaviour.
* Flutter tests were written after the Flutter code; the baseline for Step 3 is the verified end-of-Step-2 result, not a fresh re-run.
* `flutter gen-l10n` was run for the two new POS strings (generated files backed up first).

## 9. Decisions for you

1. Managers (`REPORTS_VIEW`) with **no store assigned**: today they see all receipts and, in ENFORCE, no store-scoped reports. Keep, or should every non-owner be limited to assigned stores everywhere once memberships are backfilled?
2. Should a **POS device with no register and several stores** get a picker on report/receipt screens too (today only inventory, purchasing and new-product screens), or must every POS be bound to a register first (decision 2 suggests the latter)?
3. OK that an OWNER lists every store in `/api/users/me/stores` (needed for the owner's picker)? It replaces the earlier "an owner with no grant sees no stores".
4. When should AUDIT → ENFORCE be switched? Before that, backfill `user_stores` for every non-owner (nothing is backfilled).
5. Finance reports (expenses, income, profit and loss, payables, audits): add a nullable store tag next (decisions 3 and 7), or keep them company-wide?

## 10. My next steps (not started — stopped as instructed)

Step 4 from the audit: held tickets (scoped by the shift's store, slot `store_id` as a real FK, migration V176), tables and reservations (`store_id`), kitchen/QR/waiter scoping, then per-store settings and invoice numbering.

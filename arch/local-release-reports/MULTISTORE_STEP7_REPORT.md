# Multi-store Step 7 — settings per store (and the Step 6 leftovers)

Decisions 23-26 were added to `MULTISTORE_DECISIONS.md` first (backed up before editing). No git command, no production, no existing database; the tests ran on a disposable MySQL container (now removed). Migration **V178** (`store_settings`) is new; no existing migration was touched.

## 1. Verdict
Done and verified. Settings now have three levels (company → store → device): a store value overrides the company value, empty means inherit, and every reader goes through one `SettingsResolver`. Every existing store starts with a row of NULLs, so nothing changes until someone sets a store value. The QR menu and waiter app send the table, and an unbound OWNER / all-stores screen gets every store's live events.

## 2. Leftovers from Step 6
* **QR menu app** sends `tableToken` with the product request (`QrMenuApi.getProducts(tableToken:)`, filled from the table session); the menu then shows the table's store's availability. 3 new tests; 3 existing test fakes got the new optional parameter. Nothing else in that app changed.
* **Waiter app** sends `tableId` with the catalog request (`selectedTableIdProvider`, set when a table is picked; changing it reloads the grid). 3 new tests; the existing paging test's fake got the new optional parameter. Nothing else changed.
* **Realtime (decision 23):** an unbound screen of an OWNER, or of a user who is a member of every store, receives every store's events in AUDIT and ENFORCE; any other unidentified connection still gets everything in AUDIT and nothing in ENFORCE. A device-bound screen stays fixed to its store. Tested: owner and all-stores user get both stores' events, a user of two of three stores (no device) gets none in ENFORCE.
* **Decision 24** (held tickets with a store are stock-checked against it) was already how Step 6 behaves; nothing to change.

## 3. Settings split
| Level | Fields |
|---|---|
| **Company** (`business_settings`, unchanged, no column removed) | currency, tax rules, company name / logo, invoice defaults, modules, roles, and the company *value* of every field below |
| **Store** (`store_settings`, one row per store, every column nullable = inherit) | `discount_limit_percent`, `cash_out_limit`, `refund_approval_limit`, `unassigned_ticket_alert_hours`, `held_ticket_stale_timeout_minutes`, `require_shift_for_sales`, receipt `display_name`, `address`, `phone`, `tax_id_line` (store-only; the company has none), `receipt_footer` |
| **Device** | unchanged: a POS device is bound to a register, so it works in that register's store |

**Migration V178:** creates `store_settings` (PK = `store_id`, FK to `stores`, `ON DELETE CASCADE`) and inserts one all-NULL row for every existing store. A store created later has no row until its settings are first saved; "no row" and "row of NULLs" mean the same. `MultiStoreStep7MigrationIntegrationTest` runs V1..V177 → V178 on planted company values in a two-store and a one-store database: one row per store, every value NULL, company columns untouched, a second run changes nothing, a duplicate or orphan row is refused by the database.

**`SettingsResolver`** (effective = store value if set, else company value; `storeId == null` = company value) is read by:
| Reader | Where | Store used |
|---|---|---|
| discount limit | `PolicyGate.requireDiscount`, `SaleService` (invoice discount check) | the sale's / the ticket's store |
| cash-out limit | `CashEventService` | the shift's store |
| refund approval limit | `SaleService.refundNeedsApproval` | the sale's store |
| the same three | `/api/auth/me` (via `SecurityPolicyService`) | the current store (bound device, single membership, the only store); several stores and no device = the company value |
| unassigned-ticket alert hours | `NeedsStoreService` | the manager's current store |
| held-ticket stale timeout | `HeldTicketService.autoReleaseIfStillStale` + the sweep | the ticket's own store (the sweep's coarse cut-off is the shortest of all stores', each ticket is then checked against its own) |
| require shift | `SaleService`, `PaymentService`, `CreditCollectionService` | the sale's / payment's / current store |
| receipt header and footer | `SaleService.receipt` (name, address, phone, new `taxIdLine`, footer) | the **sale's** store |
| business info for printing | `GET /api/settings/business` | the `storeId` sent, else a **bound device's** store; a caller with no store (an admin form that saves this back) gets the company values untouched, so a store value can never leak into the company by a round trip |

## 4. API
| Endpoint | Rule |
|---|---|
| `GET/PUT /api/settings/company` | `SETTINGS_MANAGE` + access to **every** store (OWNER, member of all, or any caller of a one-store shop); otherwise AUDIT logs `STORE_SCOPE_VIOLATION` and allows, ENFORCE 403 |
| `GET/PUT /api/settings/stores/{id}` | `SETTINGS_MANAGE` + access to **that** store (`StoreScopeGuard.authorize`: AUDIT logs, ENFORCE 403) |
| `GET/PUT /api/settings/store[?storeId=]` | the same for "my store": the one sent, else the device's / single store; several stores and none sent = 400 "choose a store" |
| PUT body | `{ "values": { key: value }, "clear": [ key, ... ] }`; blank text = inherit; validated (discount 0-100, limits ≥ 0, hours / minutes ≥ 1) |
| GET store | per field: `value` (own, or null), `inherited`, `company`, `effective` |
| `GET /api/auth/me` | effective limits of the current store; new `allStoresAccess` flag (who may edit the company section) |

Changes are written to the audit log (`STORE_SETTINGS_UPDATE`, `COMPANY_SETTINGS_UPDATE`). The older `PUT /api/settings/pos` (which also writes the three limits) is **unchanged** and edits the company values, as before.

## 5. Settings screens (POS and mobile, the same screen)
Settings → POS Settings has a new icon (store front) opening **Company & store settings**:
* **"Company"** section: shown only when `/me` says `allStoresAccess` (OWNER, all-stores user, one-store shop). Editable fields = the company values; saves only what changed.
* **"This store: <name>"** section: shown to every user who reaches the screen (the permission is `SETTINGS_MANAGE`). Every field shows **"Company value: X"** (inherited) or **"This store's own value"** with a **"Use company value"** button; emptying a box and saving also returns it to inherit. The alert-hours field is here. The store is the device's / the one the user picked (the same store the apps already send on reads).
* Khmer strings added (the Khmer wording is mine - please have it reviewed).
The old "approval limits" boxes on POS Settings still exist and still edit the **company** values (see disclosures).

## 6. Single-store behaviour (proved how)
`MultiStoreStep7SingleStoreAsTodayIntegrationTest` (3 tests, one-store database, no membership, no device, AUDIT and ENFORCE) checks `/api/auth/me` limits, the discount rule, `/api/settings/business` and a receipt header / footer against the company values. It uses only the old APIs, so the same class was also run against the code as it was before Step 7 (a scratch copy rebuilt from the Step 7 backups, V178 and the new classes removed): **3 of 3 pass there and 3 of 3 on the new code.** The migration test shows every store starts with all-NULL rows, and `aFreshStoreInheritsEveryCompanyValue` shows an untouched store inherits all eleven fields.

## 7. Tests
Written first: the Step 7 backend tests did not compile before any production code (24 errors: no `SettingsResolver`, no API); the Flutter tests failed to compile / run before the code in all three apps. Backend tests that failed *for a real reason* once code existed: 1 (a test-name assertion of mine).

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 6) | 1904 | 1904 | 0 | 0 | |
| New `MultiStoreStep7SettingsIntegrationTest` | 17 | 17 | 0 | 0 | 5% vs inherited 10% (7% discount needs approval in A, not in B), receipts of A and B, clearing returns to company, A-manager cannot edit B (ENFORCE) / logged (AUDIT), company settings need all-stores access, current-store endpoint, `/me`, `/business`, owner realtime |
| New `MultiStoreStep7MigrationIntegrationTest` | 2 | 2 | 0 | 0 | |
| New `MultiStoreStep7SingleStoreAsTodayIntegrationTest` | 3 | 3 | 0 | 0 | also 3/3 on the pre-Step-7 code |
| Backend full, after Step 7 | **1926** | **1926** | 0 | 0 | = 1904 + 22 |
| POS Flutter (all except `test/tools/`) | 1710 | 1704 | 6 | 0 | only the 6 known: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (compile error), `settings_modules_screen_test`; `render_receipt_png_test` not run (hangs headless); +4 new |
| Mobile Flutter | 491 | 491 | 0 | 0 | +4 new |
| QR menu Flutter | 90 | 90 | 0 | 0 | 87 + 3 new |
| Waiter Flutter | 74 | 74 | 0 | 0 | 71 + 3 new |

Isolation: container `kaknnea-multistore-mysql` (`mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, only `127.0.0.1:<random>` - not 3306/3310, random credentials in a mode-600 file never printed); the only `kaknnea*` database was `kaknnea_pos_test`; the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched; container removed, credentials shredded, scratch copy deleted.

## 8. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step7/`, list in `FILES.txt`; ★ = roles also changed it)
New — backend: `V178__store_settings.sql`, `StoreSettings`, `StoreSettingsRepository`, `SettingKey`, `SettingsResolver`, `StoreSettingsService`, `StoreSettingsController`, `StoreSettingsDtos`; tests `MultiStoreStep7SettingsIntegrationTest`, `MultiStoreStep7MigrationIntegrationTest`, `MultiStoreStep7SingleStoreAsTodayIntegrationTest`. POS and mobile: `store_settings_screen.dart` + `store_settings_screen_test.dart`. QR menu: `menu_table_token_test.dart`. Waiter: `catalog_table_id_test.dart`. Report: this file.
Modified — backend: `SecurityPolicyService`★, `PolicyGate`★, `SaleService`★, `CashEventService`★, `HeldTicketService`★, `HeldTicketStaleReleaseScheduler`, `PaymentService`, `CreditCollectionService`, `NeedsStoreService`, `MeController`★, `AuthDtos`★, `ReceiptDtos`★, `SettingsService`★, `SettingsDtos`★, `SettingsController`, `StoreScopeGuard`, `QrOrderBroadcastService`, `RealtimeStoreResolver`, `QrOrderBroadcastWebSocketHandler`. POS and mobile: `me_provider`★, `pos_settings_screen`★ (one icon button), `app_en.arb`★, `app_km.arb`★, regenerated `app_localizations*.dart`★. **Other-app edits (allowed):** QR menu `qr_menu_api.dart`, `catalog_provider.dart` + 3 test fakes (`menu_branch_name_test`, `menu_screen_overflow_test`, `menu_paging_test`); waiter `product_service.dart`, `products_provider.dart`, `table_selection_screen.dart` + `products_paging_test.dart` fake. Docs: `MULTISTORE_DECISIONS.md` (23-26), `release-prep/MULTISTORE_ENFORCE_CHECKLIST.md` (4d). Kitchen display, customer screen, barcode apps and Angular: **not edited**.

## 9. Disclosures
* **The old approval-limit boxes** on POS Settings (`PUT /api/settings/pos`) still write the **company** values and need only `SETTINGS_MANAGE`, not access to every store; the all-stores rule applies to the new company endpoint only. Decision 1 below.
* **Receipt / printing:** the backend sale receipt (`/api/pos/sales/{id}/receipt`) and `/api/settings/business` carry the store's header and footer, and the POS prints from `/business`, so a bound device prints its store's header with no POS change. Bill / report headers that the apps build themselves from `/business` follow the same value. The **tax-id line** is returned (`taxIdLine`) but the POS print layouts do not print it yet (a print-layout change, not done). PDF / email receipts (`EmailService`) still use the company name.
* A device with no register, or a mobile user with several stores who has not picked one, prints the company header (no store known).
* The unassigned-ticket alert uses the **manager's current store**, because an unassigned ticket has no store of its own.
* A store created after V178 has no `store_settings` row until its settings are first saved (it inherits everything meanwhile).
* The Khmer wording of the new strings is mine and is not reviewed. The new screen is reached from POS Settings (an icon), not from the drawer.
* **Backup slip:** I recorded the backups of `SettingsDtos.java`, `menu_branch_name_test.dart` and `menu_screen_overflow_test.dart` *after* editing them. I rebuilt the originals in `step7/` by reversing my own one-line edits (the diff against the current file is exactly those lines); every other file was backed up before its first edit.
* Not tested end to end: printing a real receipt, and the screens against the running backend.

## 10. Decisions for you
1. Should the **old approval-limit boxes** on POS Settings (company values) be removed, or made read-only, now that the new screen has them? And should `PUT /api/settings/pos` also require access to every store when it changes a limit?
2. Print the store's **tax-id line** on the POS receipt layouts (58 / 80 mm and A4)?
3. Should the **drawer / More page** get its own entry for "Company & store settings" (today: an icon on POS Settings)?
4. Should PDF / email receipts also use the sale's store header?

## 11. My next steps (not started — stopped as instructed)
Step 8: per-store invoice prefix and counter (decision 6), then the finance store tag (decision 16); before ENFORCE, work through checklist items 3, 4, 4b and 4d.

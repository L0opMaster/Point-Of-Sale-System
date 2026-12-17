# Multi-store audit — Step 1 (read-only)

Scope: `backend-spring-boot`, `frontend-flutter-pos`, `frontend_flutter_mobile_app`. No test run, no database touched, no file changed except this report.
Paths below are relative to `MenaLeabTest/`. Backend paths are shortened: `S/` = `backend-spring-boot/src/main/java/com/kaknnea/pos/service/`, `C/` = `.../controller/`, `M/` = `backend-spring-boot/src/main/resources/db/migration/`.
Method: static reading of migrations, entities, controllers, services and Flutter sources. Nothing was executed, so "behaviour" statements are from code, not from a run.

---

## 0. How store scope works today (the model)

* `stores` table: created in `M/V14__payment_system.sql:84`; `updated_at` added in V21. A fresh database gets exactly **one** store: `M/V28__stock_items_and_movements.sql:4-6` inserts "Main Store" when `stores` is empty. No other migration inserts a store. Registers are not seeded: the first shift open auto-creates a default register (`S/RegisterService.java:100-106`). `user_stores` is not backfilled (`M/V157__user_stores.sql:7`), so no existing user has a membership.
* A store is created by `POST /api/stores` (`C/StoreController.java:46`, `PERM_STORE_MANAGE`), a register by `POST /api/registers` (`C/RegisterController.java:31`), a device is bound with `PUT /api/devices/{id}/register` (`C/DeviceController.java:36`), a user is granted a store through `UserStoreService.grant` (`S/UserStoreService.java:62`, reached from `C/UserController.java`).
* **A sale has no store column.** `sales` has `shift_id`; the store of a sale is the store of its shift (`S/SaleService.java:3897-3900`, comment "a sale has no store of its own"). A shift has `store_id` (V56) and `register_id` (V150). Payments have `store_id` (V14/V16).
* **Trusted store for a caller** (`security/StoreAccessService.java`): a POS device bound to a register → that register's store (header `X-Register-Id` is not proof). An unbound client (mobile app) → active rows in `user_stores`. `requireStoreAccess` is the guard; `resolveStoreId` accepts a missing id only when the caller has exactly one permitted store.
* **Where the apps get "the current store":**
  * POS: `inventoryStoreProvider` ← `deviceRegisterProvider` ← `GET /api/devices/current` (device → register → store). Comment in `frontend-flutter-pos/lib/features/inventory/providers/inventory_store_provider.dart:1-6`: no default store, no first-store.
  * Mobile: `storeContextProvider` ← `GET /api/users/me/stores` (memberships), user picks one (`frontend_flutter_mobile_app/lib/core/providers/store_context_provider.dart`). Used only by inventory screens, shift open (`features/pos/services/shift_service.dart:45-48`) and reports.
  * Backend `GET /api/auth/me` returns `defaultStoreId` = the **first** membership (`C/MeController.java:56`).

---

## 1. Per-feature audit

Legend for endpoint scope: **STORE** = checks/filters by caller's store · **PARAM** = optional `storeId` parameter, not authorized · **NONE** = not store-aware at all.

### 1. Register (selling screen: carts, sales, payments, cash events, QR/waiter orders)

1. **Tables.** `sales` — no store_id (V1; store via `shifts.store_id`, V56). `sale_lines`, `carts` (`store_id`, V13:9), `payments` (`store_id`, V14:9, V16:7), `cash_events` (V43, no store column; via shift), `devices.register_id` (V151), `registers.store_id` (V150:11), `stock_items`/`stock_movements` (`store_id`, V28).
2. **Endpoints** (`C/SaleController.java`, base `/api/pos/sales`): create `POST :33`, update `PUT /{id}:39`, pay `:136`, credit `:142`, refund `:155`, void `:109`, kitchen ticket `:96` — no controller guard; the store is derived from the shift in service code. The shift is the caller's register's shift (`ShiftResolver`). Stock deduct/restore resolves the store from the sale's shift, else register store, else the only store, else error (`S/InventoryStoreResolver.java:22-42`) → **STORE, correct**. Stock-availability pre-check on drafts silently skips when the store is unknown (`S/SaleService.java:2620-2622`, `2664-2666`).
   `GET /api/products/pos-catalog` (`C/ProductController.java:39`) takes an optional `storeId`; **with none, stock = sum over all stores** (`S/ProductService.java:914-925`, `else` branch).
   `GET /api/pos/sales/awaiting-kitchen` `:225`, `GET /api/pos/kitchen-tickets` (`C/KitchenTicketController.java:53`) — **NONE**.
3. **Hardcoded store.** `S/ProductService.java:740-748` `resolvePrimaryStore()` = store id 1, else first store, else *creates* "Main Store" — used when a product is created with initial stock (`:282-283`, `:588`, `:757`, `:767`). Fully described under Items.
4. **App sends the store?** POS: **no** — `product_service.dart:133,160,180,190` call `/api/products/pos-catalog` without `storeId`, so the product grid shows the all-store total. Sales/payments rely on shift + device headers (`core/services/device_headers.dart`), which is correct for money. Mobile: no register binding; sale store comes from the shift opened with a chosen `storeId`.
5. **Verdict: MIXED — money and stock movements are PER STORE (correct); catalog stock display and kitchen/awaiting lists are GAP.**

### 2. Held Tickets (open tickets, predefined slots, split/merge/move)

1. **Tables.** Held tickets are `sales` rows with status HOLD/IN_PROGRESS/DRAFT (no store column; store via shift). `predefined_tickets.store_id` is **VARCHAR(80)** free text (V49:57), not an FK to `stores`. `ticket_operation_log` (V49) — no store.
2. **Endpoints** (`C/HeldTicketController.java`, `/api/pos/open-tickets` and `/api/pos/held-tickets`): `GET :28` takes optional string `storeId`/`terminalId`/`shiftId`; `S/HeldTicketService.java:128-130` loads **all** open tickets (`SaleRepository.findOpenTickets`, `repository/SaleRepository.java:225-236`) and filters in memory only if `storeId` was sent; the filter compares the slot's text store id (`:952-958`), so tickets without a slot are never excluded. `split/merge/move/assign/void/release/PATCH/DELETE` — no store check. Predefined slots: `GET/POST/PUT/DELETE /api/pos/predefined-tickets` take `storeId` as text from the request body/param (`:866-914`), no authorization. All **PARAM/NONE**.
3. **Hardcoded store.** None found in this feature.
4. **App.** POS `held_ticket_service.dart:162` calls `GET /api/pos/open-tickets` with **no params**; mobile `held_ticket_service.dart:15` same. So every device sees every store's open tickets and table bills.
5. **Verdict: GAP.** A second store's cashier would see, resume and void the first store's open tickets.

### 3. Inventory Management (stock, adjustments, counts, valuation, transfers, production, purchasing, suppliers)

1. **Tables.** `stock_items` (V28:15 `store_id NOT NULL`, unique `(store_id, product_id)`), `stock_movements` (V28:43-57), `inventory_snapshots` (V50:223, unique V155), `stock_transfers` (`from_store_id`/`to_store_id`, V55:3-4), `production_orders` (V58:27), `purchase_orders` (V51:246 NOT NULL), `goods_receipts` (V51:279), `purchase_returns` (V51:358), `purchase_rfqs` (V60:4 NULL), `purchases` (V81:35 NULL), `supplier_invoices` (V85:12 NULL), `price_lists` (V51:81 NULL), `daily_purchases` (V147, **no store**), `delivery_notes` (V58, no store; store via sale shift), `suppliers`, `supplier_payments`, `supplier_catalog_items` (no store, correctly shared).
2. **Endpoints.**
   * `C/InventoryController.java` — `GET /stocks :24`, `POST /stocks/in :31`, `/stock-in :38`, `/stocks/adjust :45`, `/adjust :52`, `GET /valuation :59`, `/movements :66`, `/counts :73`, `POST /counts/entry :82`, `/counts/post :90`: each calls `storeAccess.requireStoreAccessOrDefault` → **STORE**. `C/InventorySnapshotController.java:25` **STORE**.
   * Transfers `C/StockTransferController.java:20-38`: list = only transfers touching a permitted store (`S/StockTransferService.java:44-50`); create resolves the source from the caller → **STORE**.
   * Production `C/ProductionController.java:29-91`: list/create/check-availability use `storeAccess` (`S/ProductionService.java:114,165-169,182,468`) → **STORE**. Recipes (`:29-50`) shared, correct.
   * `POST /api/purchases` `C/PurchaseController.java:36` → `storeAccess.requireStoreAccessOrDefault` (`S/PurchaseService.java:50`), receive `:42` checks (`:110`) → **STORE**. **`GET /api/purchases :30` is `findAll()` (`S/PurchaseService.java:42`) → NONE.**
   * Purchasing documents (`C/PurchaseOrderController.java`, `GoodsReceiptController`, `PurchaseReturnController`, `PurchaseRfqController`, `SupplierInvoiceController`): receipt posting checks access (`S/PurchasingWorkflowService.java:401,1000,1020,1092,1104`), **but create/update of PO, return and RFQ go through `resolveStore(...)` (`:1290-1293`) which only does `findById` — no access check — and falls back to store 1** (see §3). List endpoints: **NONE** (all stores). Dashboard low-stock `purchasingDashboard` (`:1296-`) uses `findLowStockItems`, all stores.
   * `C/DailyPurchaseController.java:33-63`, `C/DeliveryNoteController.java:25-45` — **NONE**.
3. **Hardcoded store.** `S/ProductService.java:740-748, 757, 767`; `S/PurchasingWorkflowService.java:249, 744, 801`. Details in §3.
4. **App.** POS and mobile always send the trusted store on stock, counts, transfers, valuation, production, purchase orders: POS `inventory_service.dart:75,113,130,146,158,253,299`, `production_service.dart:92`; mobile uses its selected store (`core/widgets/store_gate.dart`). Source = device binding (POS) / membership selection (mobile).
5. **Verdict: PER STORE (correct) for stock/counts/transfers/production/receiving; GAP for purchasing document lists/creation and product initial stock.**

### 4. Receipts (sales history, reprint, PDF, e-mail)

1. **Tables.** `sales`, `sale_lines`, `payments` — store only through shift (sales) or `payments.store_id`. Invoice numbering: `invoice_settings` is a single row with one `next_number` (`domain/InvoiceSettings.java:20`) — **global counter, no store prefix**.
2. **Endpoints.** `GET /api/pos/sales :231` (list): `S/SaleService.java:3779-3790` calls `limitToOwnStore` (`:3878-3894`) which (a) does nothing for any caller holding `REPORTS_VIEW`, and (b) for others only *logs* a violation and still returns everything unless the policy mode is ENFORCE (default mode is AUDIT per my memory notes; `PolicyGate.java:89,119`). `GET /{id} :45` (`S/SaleService.java:500-503`), `/{id}/receipt :168`, `/bill/{n} :175`, `/combined-bill/{n} :182`, `/{id}/invoice.pdf :188`, `POST /{id}/email :195` — **NONE** (any id readable by any `POS_SALE` caller). Reprint has a date rule only (`:3855-3864`).
3. **Hardcoded store.** None.
4. **App.** Neither app sends a store on receipt list calls.
5. **Verdict: GAP.** Store is derivable but never enforced on read; numbering is shared.

### 5. Reports

1. **Tables.** Sales/payments via shift or `payments.store_id`; `purchase_orders`, `goods_receipts`, `supplier_invoices`, `stock_movements` have stores; `expenses`, `other_incomes`, `payroll_*`, `employee_*`, `customer_credit_*`, `eod_*` snapshots have **no store** (see Finance).
2. **Endpoints** (`C/ReportController.java`, 36 GETs):
   * Optional `storeId` filter, **PARAM** (value is not authorized; omitted = all stores): `/daily :38`, `/sales :58`, `/sales-summary :75`, `/purchase-summary :143`, `/payment-in-out :153`, `/cogs :192` (implementations: `S/ReportService.java:303,471,498,711-726,1989`; `S/FinancialReportService.java:243,545`; `S/DailyFinancialReportService.java:548-571` validates existence/consistency only).
   * **STORE:** `/inventory-valuation :337` only (`storeAccess.resolveReadScope`, `:343`).
   * **NONE** (no store parameter): `/sales-by-item :90`, `/sales-by-modifier :104`, `/discounts :117`, `/tax-report :130`, `/expense :166`, `/profit-loss :182`, `/income :205`, `/gross-profit :215`, `/purchase-cost :228`, `/tax :281`, `/payables :287`, `/monthly :293`, `/top-products :299`, `/payment-mix :311`, `/cashier-performance :324`, `/category-performance :347`, CSV exports `:237-283`, audit reports `:368-440`. Also `C/OwnerReportController` (4 endpoints), `C/FinanceController` (ap/ar), `C/PurchasingInsightsController`.
   * X/Z reports (`C/XReportController`, `C/ZReportController`) are per shift, hence per store/register — **STORE** by construction.
3. **Hardcoded store.** None.
4. **App.** POS daily report sends `storeId`/`registerId`/`shiftId` filters picked on the screen (`daily_report_provider.dart:21,151-175`); `report_service.dart:197,230,446` sends a store for sales/purchase/payment reports only when the user chose one. Neither app defaults to the caller's store.
5. **Verdict: GAP.** Reports default to "all stores", the filter isn't authorized, and most reports (and every finance report) cannot be split by store at all.

### 6. Items (products, categories, modifiers, units, price lists, discounts, bundles)

1. **Tables.** `products`, `categories`, `product_images`, `modifier_*`, `units`, `product_unit_conversions`, `product_bundle_components`, `discounts`, `payment_methods`, `currencies` — **no store column** (one catalogue). `price_lists.store_id` is nullable (V51:81). Stock by store is in `stock_items`.
2. **Endpoints** (`C/ProductController.java`, `/api/products`): catalogue CRUD is **NONE** (shared, intended). `GET /api/products`, `/pos-catalog`, `/inventory-catalog`, `/purchasable-catalog` (`:29-60`) take optional `storeId` — **PARAM**, unauthorized; omitted = all-store total. `PriceListController` (3 endpoints) — **NONE**.
3. **Hardcoded store.** `S/ProductService.java:740-748` (`findById(1L)`, else `findAll().findFirst()`, else creates "Main Store"); used by `recordInitialStockMovement` (`:755-764`) and `ensureStockItem` (`:766-778`) when a product or import row carries `initialStock` (`:282-283`, `:588`). In a multi-store shop the initial stock always lands in store 1 whatever store the cashier works in.
4. **App.** No store sent on catalogue reads (see Register).
5. **Verdict: SHARED (correct) for the catalogue; the stock number it shows and the initial-stock write are GAP (counted under Register / Inventory).**

### 7. Employees (employees, advances, payroll, employee expenses)

1. **Tables.** `employees`, `employee_expenses`, `employee_advances`, `employee_advance_payments`, `payroll_runs`, `payroll_lines` (V92) — **no store column**. Login users (`users`) are separate; membership in `user_stores` (V157).
2. **Endpoints** (`C/EmployeeController.java`, 27 endpoints) — **NONE**. `S/EmployeeService.java` has no store reference.
3. **Hardcoded store.** None.
4. **App.** Not used in the POS/mobile drawers audited beyond finance screens; no store sent.
5. **Verdict: SHARED today (correct for one company-wide staff list). GAP if payroll must be per store** — decision needed (D3).

### 8. Customers (customers, credit, loyalty, collections)

1. **Tables.** `customers`, `customer_credit_accounts` (V20), `customer_credit_opening_balances`/`_allocations` (V47), `customer_adjustments` (V79), `rewards`/`points_transactions` (V134), `sale_credit_returns` (V154) — **no store column**. `payments.store_id` records where a repayment was taken.
2. **Endpoints** (`C/CustomerController.java` 13, `C/CreditCollectionController.java` 2, `C/LoyaltyController.java` 5) — **NONE** (shared). Repayments `POST /api/pos/sales/{id}/repayments :161` stamp the shift's store on the payment (`S/SaleService.java:978`, `2467`).
3. **Hardcoded store.** None.
4. **App.** No store sent on `/api/customers` (`frontend_flutter_mobile_app/.../customer_service.dart:27-52`).
5. **Verdict: SHARED (correct)** for a chain with one customer base. Credit balances are company-wide; reporting of credit/AR cannot be split by store.

### 9. Tables (dining tables, dining sessions, QR tokens)

1. **Tables.** `tables` (V41), `dining_sessions` (V123) — **no store column**.
2. **Endpoints** (`C/TableController.java` 11, `C/DiningSessionController.java` 11) — **NONE**. `S/TableService.java` has no store reference; `S/DiningSessionService.java` one incidental word.
3. **Hardcoded store.** None.
4. **App.** No store sent.
5. **Verdict: GAP.** Physical tables belong to one store; two stores would share and collide on table numbers (`findByTableNumber`, `S/HeldTicketService.java:223`).

### 10. Reservations

1. **Tables.** `reservations` (V120) — **no store column** (links to `tables`).
2. **Endpoints** (`C/ReservationController.java`, 8) — **NONE**. `S/ReservationService.java` has no store reference.
3. **Hardcoded store.** None.
4. **App.** No store sent.
5. **Verdict: GAP** (same reason as Tables; moves together with Tables).

### 11. Shifts (open/close, cash events, variance approval, registers)

1. **Tables.** `shifts.store_id` (V56), `shifts.register_id` (V150; unique active shift per register), `registers.store_id` (V150), `shift_z_reports`/`z_report_counters` (V152), `cash_events` (via shift).
2. **Endpoints** (`C/ShiftController.java`): `POST /open :42` — **STORE** (`S/ShiftService.java:555-585`: bound register → its store; unbound + store/register → membership check; neither → only if exactly one store exists, else 400). `close :48`, `cash-events :90/:99`, `close-precheck :55` — per shift. **`GET /api/shifts :24` and `/history :36` → `shiftRepository.findAll()` (`S/ShiftService.java:71-73`), `GET /pending-approval :70` (`:428-431`) → NONE** (all stores, any `SHIFT_MANAGE`). `GET /api/registers :25` — optional `storeId` **PARAM**, unauthorized (`S/RegisterService.java:34-38`); `POST/PUT :31/:37` guarded by role, not by store.
3. **Hardcoded store.** `S/ShiftService.java:575-585` single-store fallback (`stores.get(0)`) is guarded: it fires only when exactly one store exists; otherwise 400 — acceptable, listed for completeness. Auto-created default register: `S/RegisterService.java:100-106`.
4. **App.** POS gets register/store from the device binding; mobile sends the selected store (`shift_service.dart:45-48`).
5. **Verdict: PER STORE (correct) for opening/closing/cash; GAP for the manager list/approval views (all stores shown).**

### 12. Settings

1. **Tables.** `business_settings` (V1; one row, `findFirstByOrderByIdAsc` — `S/ZReportService.java:201`, `S/PaymentService.java:302`, `S/CreditCollectionService.java:213`, `S/SaleService.java:336,3616,4094`, `S/HeldTicketService.java:507`), `invoice_settings` (V20; one row), `system_settings` (V102; key/value), `payment_settings` (**V14:94 has `store_id` UNIQUE, but no entity or repository uses it** — grep for `PaymentSettings` found nothing), `payment_methods`, `currencies`, `discounts` (global), `registers` (per store), `user_stores`.
2. **Endpoints** (`C/SettingsController.java`, 35 endpoints under `/api/settings`): all **NONE** — they read and write the single row. `GET /api/stores :27`, `POST :46`, `PUT /{id} :52` are the only store-aware ones. `GET /api/stores/destinations :40` is by design.
3. **Hardcoded store.** None. (Implicit "one company/one store" assumption throughout.)
4. **App.** POS Settings and the mobile settings screens edit the single row; no store sent.
5. **Verdict: SHARED today, by accident rather than by design — GAP for the per-store items listed in the Settings table below.**

### 13. My account & device

1. **Tables.** `users`, `user_roles`, `user_stores` (V157), `devices` (V19, `register_id` V151, unique per register), `login_audit_logs`.
2. **Endpoints.** `GET /api/auth/me :38` returns stores + `defaultStoreId`; `GET /api/users/me/stores`; `GET /api/devices/current :30` (`isAuthenticated`), `GET /api/devices :24`, `PUT/DELETE /{id}/register :36/:43` (move across stores needs `allowStoreChange`, `S/DeviceService.java:84-87`) — **STORE**.
3. **Hardcoded store.** `C/MeController.java:56` `defaultStoreId = stores.get(0)` — first membership, even with several memberships (a hint to the client, not authority; the backend re-checks every request).
4. **App.** POS drawer footer shows store · register from the device (`_pos_drawer.dart:360-378`); mobile has a store picker.
5. **Verdict: PER STORE (correct).** Minor: `defaultStoreId` ignores a "last used" choice.

---

## 2. Hardcoded / "first store" usage found

| # | Location | What it does | Risk |
|---|---|---|---|
| 1 | `S/ProductService.java:740-748` (used `:282-283`, `:588`, `:757`, `:767`) | `findById(1L)` → else `findAll().findFirst()` → else creates "Main Store"; target of initial stock + its movement | **High** — initial stock lands in store 1 regardless of caller; can even create a store |
| 2 | `S/PurchasingWorkflowService.java:801` (`applyPurchaseOrder`) | `resolveStore(request.getStoreId(), 1L)` — PO with no store → store 1; also no `storeAccess` check | **High** |
| 3 | `S/PurchasingWorkflowService.java:249` (RFQ → PO) | `rfq.getStore() != null ? ... : resolveStore(null, 1L)` | Medium |
| 4 | `S/PurchasingWorkflowService.java:744` (purchase return) | fallback `1L` when no goods receipt; no `storeAccess` check | Medium |
| 5 | `S/PurchasingWorkflowService.java:850` + `:1290-1293` | `resolveStore` = plain `findById`, never authorizes the store | Medium (any purchaser can address any store) |
| 6 | `S/InventoryStoreResolver.java:36-38` | `stores.get(0)` when exactly one store exists; else error | Low — guarded, intended single-store compatibility |
| 7 | `S/ShiftService.java:575-585` | same single-store fallback for opening a shift | Low — guarded |
| 8 | `C/MeController.java:56` | `defaultStoreId` = first membership | Low |
| 9 | `M/V28__stock_items_and_movements.sql:6, 32, 49` | migration backfills `stocks`→`stock_items` and `stock_movements.store_id` with store `1`, seeds "Main Store" | Historical; fine for existing data, but it is why legacy rows are all store 1 |
| 10 | `S/StoreAccessService.java:122` (`findAll()` to test "all stores") | not a default, shown for completeness | None |

Not hardcoded but equivalent in effect: **no store filter and no default** on catalog stock (`ProductService.java:914-925`), held tickets (`HeldTicketService.java:128-130`), `GET /api/purchases` (`PurchaseService.java:42`), `GET /api/shifts` (`ShiftService.java:71-73`), QR menu (below).

---

## 3. Finance data and Settings

### Finance (expenses, other income, payroll, customer credit)

| Data | Table (migration) | Store column? | Report filtering |
|---|---|---|---|
| Expenses, expense categories | `expenses`, `expense_categories` (V74) | **No** | `/api/reports/expense :166`, `/profit-loss :182` — no store parameter |
| Other income | `other_incomes`, `other_income_categories` (V88) | **No** | `/api/reports/income :205`, profit-loss — no store parameter |
| Payroll, advances, employee expenses | `payroll_runs/lines`, `employee_*` (V92) | **No** | none |
| Customer credit / AR | `customer_credit_accounts` (V20), `_opening_balances`/`_allocations` (V47), `customer_adjustments` (V79) | **No** | `/api/finance/ar-summary` global; repayment `payments.store_id` exists but AR reports don't use it |
| Supplier AP | `supplier_invoices` (V85 `store_id` NULL), `supplier_payments` (no store) | invoices yes, payments no | `/api/finance/ap-*` global; `purchase-summary` has an optional `storeId` |
| EOD snapshots | `eod_*` (V40) | **No** | global |

Consequence: with two stores, `/profit-loss` mixes store 1 and store 2 sales (sales are per shift/store) with a single shared expense pool; a per-store P&L is impossible today.

### Settings: company-wide vs per store

| Setting | Lives today | Should be |
|---|---|---|
| Business name, logo, KHQR, address, phone, website, menu base URL | `business_settings` single row (`domain/BusinessSettings.java:16-42`) | Company-wide, except address/phone per store |
| Tax rate / tax mode, currency, default language, loyalty program, units, payment methods, currencies, discount presets | `business_settings` / catalogue tables, single row | Company-wide (currency possibly per store — decision D5) |
| Receipt header/footer, receipt paper width, auto-print, show-customer/barcode | `business_settings.receipt_*` / `invoice_settings.footer` single row | Per store (footer/address at least) |
| Printers (receipt/invoice printer name/type/address, kitchen printer) | `invoice_settings.printer_*` (`domain/InvoiceSettings.java:32-38`), `business_settings.kitchen_printer_name` — single rows; POS also has `printer_profile.dart` on the device (where it is persisted was not verified) | Per device/register (hardware is local) |
| Discount limit %, cash-out limit, refund approval limit | `business_settings` (V172, V174) single row, "store settings … in the store's currency" | Per store (limits are in the store's currency) |
| Require shift for sales, kitchen send enabled, held-ticket stale timeout, reservation grace minutes, low-stock alert + email, cash rounding | `business_settings` single row | Per store |
| Registers | `registers` per store (V150) | Per store (already correct) |
| Opening hours | **No such setting exists** (grep of backend + POS found none) | Per store, if wanted |
| Invoice prefix + next number | `invoice_settings` single row | Per store (prefix) or at least per-store counter |
| `payment_settings` (V14) | table with `store_id` exists, **unused by any code** | Dead table; either wire or drop later |

### Kitchen tickets and QR menu / waiter catalog

* **Kitchen tickets:** `kitchen_tickets` (V126) has no store column; a ticket belongs to a sale, whose store is the shift's. `GET /api/pos/kitchen-tickets` (`C/KitchenTicketController.java:53`) returns every store's tickets; the kitchen display is fed by a WebSocket broadcast with no store channel (`S/QrOrderBroadcastService`). One kitchen screen would show all stores' orders.
* **QR menu (public):** `GET /api/public/qr/products` → `QrOrderService.listProducts` calls `productService.posCatalog(null, …)` (`S/QrOrderService.java:120`): stock = **sum of all stores**. QR orders are created with no shift (`S/QrOrderService.java:212-216` validates availability, which is skipped when the store is unknown, `S/SaleService.java:2620-2622`); the store is only fixed at payment from the paying shift (`InventoryStoreResolver.resolve(sale, pendingShift, …)`). The "reserved by open orders" query counts shift-less orders against **every** store (`repository/SaleRepository.java:380`: `sh is null or sh.store.id = :storeId`). QR table tokens map to global `tables`, so the table does not say which store.
* **Waiter orders:** `POST /api/pos/waiter-orders` (`C/WaiterOrderController.java:35`) → same availability check via `validateStockAvailableConsideringOpenOrders` (`S/WaiterOrderService.java:137`); no store passed.

---

## 4. Verdicts at a glance

| # | Feature | Data scope today | Verdict |
|---|---|---|---|
| 1 | Register | Money/stock by shift→store; catalog stock = all-store sum; kitchen/awaiting lists global | MIXED (GAP in catalog stock) |
| 2 | Held Tickets | Global list; slot `store_id` is free text | **GAP** |
| 3 | Inventory Management | Core STORE-guarded; purchasing docs/lists unguarded; initial stock → store 1 | PER STORE + GAP (purchasing) |
| 4 | Receipts | Shift-derived store, never enforced on read; one number counter | **GAP** |
| 5 | Reports | Optional unauthorized `storeId`; most + all finance reports unsplittable | **GAP** |
| 6 | Items | One catalogue (correct); stock figure/initial stock leak | SHARED (correct) |
| 7 | Employees | One company list, no store | SHARED (decision D3) |
| 8 | Customers | One customer base, store on payments | SHARED (correct) |
| 9 | Tables | Global tables | **GAP** |
| 10 | Reservations | Global | **GAP** |
| 11 | Shifts | Open/close PER STORE; list/approval global | MIXED |
| 12 | Settings | Single row for everything | **GAP** (per-store values) |
| 13 | My account & device | Membership + device binding | PER STORE (correct) |

**Overall:** the safety layer for inventory and money movement (device→register→store, membership, `StoreAccessService`) is solid and correct. The data and read layers outside inventory are single-store: no store on tables/reservations/held tickets/expenses/settings, reads unfiltered, a few hardcoded `1`s. A second store in a live database today would work for stock and cash, and would silently share everything else.

---

## 5. Proposed fix steps (highest risk first)

| # | Step | Changes | Size | Single-store-shop risk |
|---|---|---|---|---|
| 1 | **Remove hardcoded store 1** in `ProductService` (initial stock) and `PurchasingWorkflowService` (PO/RFQ/return); route through `StoreAccessService.requireStoreAccessOrDefault`; require a store for initial stock | Backend; POS/mobile send the trusted store on product create/import and PO create | Small–medium | A shop with exactly one store keeps working (the "single permitted store" default still resolves). Callers with no store/membership now get 400 instead of silent store 1 — check mobile users have memberships |
| 2 | **Store-scope the stock the catalog shows**: POS/mobile pass the trusted store to `pos-catalog` / `inventory-catalog`; QR/waiter catalog takes a store (from the QR table's store, step 6); fix shift-less reservation counting (`SaleRepository.java:380`) | Backend + POS + mobile | Small | None for one store (sum = the store). Must not break page/size params |
| 3 | **Authorize and default read scope on reports/receipts/shifts**: default `storeId` to caller's permitted scope; run `resolveReadScope` on every report that takes `storeId`; filter `/api/shifts`, `/history`, `/pending-approval`, `GET /api/purchases`, purchasing lists by permitted stores; enforce store on `GET /sales/{id}`, receipt, bill, PDF, e-mail | Backend (+ small POS/mobile dropdown change) | Medium | OWNER/all-store users keep seeing everything; AUDIT-mode behaviour change: decide whether to enforce now (D4) |
| 4 | **Held tickets**: scope list/actions by the shift's store (derived), pass nothing from the client; convert `predefined_tickets.store_id` from free text to a real store FK (migration with backfill) | DB (V176+), backend, POS, mobile | Medium | Backfill must map existing text store ids to the one real store; slots with unknown text need a manual decision |
| 5 | **Tables + reservations get `store_id`** (backfill to the only store; unique table number per store), table/reservation lists filtered by caller's store, QR token → table → store | DB, backend, POS, mobile, QR app (read-only here, flag only) | Medium | Backfill with the single store; unique constraint change must not fail on existing data |
| 6 | **Kitchen/QR/waiter**: kitchen ticket list + WebSocket channel per store; QR orders take the store from the table | Backend, kitchen display (read-only app: flag only) | Medium | One store: unchanged if the default channel is kept |
| 7 | **Per-store settings**: new `store_settings` (limits, receipt header/footer, require shift, kitchen send, stale timeout, grace minutes, low-stock alert); read as "store row, else company row"; per-register printer config | DB, backend, POS settings, mobile | Medium (split in two) | Fallback to the existing single row keeps current values; limits are currency-sensitive (V172) |
| 8 | **Finance by store**: nullable `store_id` on `expenses`, `other_incomes`, `payroll_runs`; report filter; "all stores" stays default | DB, backend, POS/mobile finance forms | Medium | Existing rows stay NULL = "company-wide"; P&L must keep summing them in the all-stores view |
| 9 | **Per-store invoice numbering** (prefix or counter per store) | DB, backend | Small–medium | Must not change numbers for single-store shops; V159-style uniqueness checks apply |
| 10 | Housekeeping: `defaultStoreId` = last used; decide on dead `payment_settings`; Employees per store if D3 says so | Backend / DB | Small | Low |

Suggested split of work: Steps 1–3 are the safety release; 4–6 the "operations" release; 7–9 the "configuration/finance" release.

---

## 6. Decisions for you

1. Is "multiple stores" one company with shared staff, customers, catalogue and prices (current model), or separate franchises that must not see each other? This decides Steps 3 and 8.
2. May a user with several store memberships switch store at runtime on a POS device, or is a POS device fixed to its register's store (current)? Mobile picks a store per session today.
3. Employees and payroll: one company-wide list, or per store (needs `store_id` + permission scope)?
4. Receipts/reports: turn store enforcement on now (blocking), or keep AUDIT mode (log only) for one more release? Enforcing changes behaviour for existing users with no `user_stores` rows (none are backfilled).
5. Currency and tax: one currency/tax rate for the company, or per store? (V172 limits are tied to the currency.)
6. Invoice numbers: one global sequence, or a prefix/counter per store?
7. Customer credit: shared across stores (current) or per store? Affects who can collect on whose debt.
8. Product catalogue and price lists: are prices the same in every store? (`price_lists.store_id` exists, nullable.)
9. Who may create stores/registers and assign devices/memberships (today `PERM_STORE_MANAGE` / `MANAGE` constants)? Confirm the owner-only rule.

---

## 7. Disclosures

* Read-only static audit. No tests, no database, no process started or stopped, no git command run.
* The endpoint counts per controller come from counting mapping annotations; per-endpoint scope for Employees, Customers, Tables, Reservations, Settings, Finance, Expenses and Other Income was concluded from "no store reference anywhere in the controller or service" (grep), not from reading every method body.
* Not verified: where the POS printer profile is persisted; the QR app, waiter app, kitchen display and customer-screen apps (read-only/out of scope here) were not read; the Angular app was not looked at.
* The default policy mode being AUDIT comes from my saved notes of earlier work, not from a fresh check of the configuration.
* "Fresh database has one store" is read from V28 (conditional insert when `stores` is empty); not run.

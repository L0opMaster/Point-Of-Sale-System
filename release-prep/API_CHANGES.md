# API changes in this release (for any client other than the two Flutter apps)

Prepared 2026-10-17 (Stage 11) from the backend source in the working tree. **Written for:** developers of any other client of this backend (an admin web app, scripts, integrations). Not a statement that the release is ready.

**How "old" was established.** The previous behaviour of the stock endpoints was read from the committed (HEAD) source. For the other endpoints it comes from code comments and the stage reports (which say "there is no default store any more" and similar), **not** from a diff of every file. Before relying on a row marked *(inferred)*, run `git diff HEAD -- <file>` for the file named in it.

## 0. Error formats (all clients)

| Situation | Status | Body |
|---|---|---|
| Business rule broken (quantity, store, reason, uniqueness...) | 400 | `{"message": "<text>"}` |
| Bean validation (a required field missing/blank/out of range) | 400 | `{"message": "Validation failed", "errors": {"<field>": "<text>"}}` |
| Not allowed (no permission, or a store the caller may not use) | 403 | `{"message": "Access Denied"}` |
| Not found | 404 | `{"message": "<text>"}` |

Show `message` to the user; do not parse its wording (it is English text and can change). Branch on the status code.

## 1. Product update ignores `cost`

`PUT /api/products/{id}` **no longer changes the cost of an existing product.** `cost` may still be sent (it is accepted and ignored), the response is 200, and the response body carries the cost on record. A new product (`POST /api/products`) still takes `cost`. The cost of an existing product now changes only by (a) goods receipts (weighted average, automatic) and (b) the new endpoint below.

Old: `PUT /api/products/7` with `"cost": 3.10` set the cost to 3.10.
New: the same request returns 200 with `"cost": 2.86` (unchanged). **A client that lets users edit the cost on an existing product shows a success message and the old cost comes back, silently.**

### `PUT /api/products/{id}/cost` (new)

Permission `PERM_PRODUCT_MANAGE` (403 otherwise). Takes the same lock as a goods receipt and writes an audit entry (`PRODUCT_COST_ADJUST`).

```
PUT /api/products/7/cost
{ "newCost": 3.10, "reason": "Supplier price list changed" }

200 -> the product (ProductResponse), "cost": 3.10
400 -> {"message": "Validation failed", "errors": {"reason": "must not be blank"}}      (reason missing/blank)
400 -> {"message": "The new cost must be zero or more"}
400 -> {"message": "The cost can have at most 2 decimal places and 16 integer digits"}
400 -> {"message": "The reason can have at most 500 characters"}                        (reason max 500)
403 -> {"message": "Access Denied"}                                                      (no PERM_PRODUCT_MANAGE)
```

**What a client must change:** make the cost read-only when editing an existing product, and add an "Adjust cost" action that calls this endpoint with a reason. Do not send `cost` as a way to change it.

## 2. Store rules for stock endpoints

The rule: **a `storeId` sent by a client is a request, not proof.** The caller may use a store only if (a) the caller's device is bound to a register of that store, or (b) for a caller without a bound device (for example a web admin or the mobile app), the user has an **active membership** of that store (`PUT /api/users/{userId}/stores/{storeId}`, ADMIN or OWNER; `GET /api/users/me/stores` lists the caller's own). Roles (OWNER, MANAGER...) grant no store. Anything else is **403** and nothing is read or written. There is no "store 1" and no "first store" default.

**Single-store fallback (one rule, one place: `StoreAccessService#requireStoreAccessOrDefault`).** On the endpoints below, `storeId` may be left out:
- `storeId` **given**: used as sent, and authorized exactly as before (403 if the caller may not use it; it is **never** replaced by the caller's own store).
- `storeId` **missing** and the caller has **exactly one** permitted store (a bound device's register store, or the only active membership): that store is used.
- `storeId` **missing** and the caller has **none**: `400 {"message": "Store is required: send storeId (this user has no assigned store)"}`.
- `storeId` **missing** and the caller has **several**: `400 {"message": "Store is required: this user has several stores, send storeId"}`.

**Every existing user who is not on a bound POS device has no store until an administrator grants memberships.** V157 grants nothing. After the release, grant them (`STORE_MEMBERSHIP_PLAN.md`) or every store-scoped call returns 403 (store named) / 400 (store left out).

| Endpoint | `storeId` | Notes |
|---|---|---|
| `POST /api/inventory/stocks/adjust`, `/adjust` | optional (body) | fallback as above |
| `POST /api/inventory/stocks/in`, `/stock-in` | optional (body) | fallback as above *(HEAD: optional, no store check at all)* |
| `GET /api/inventory/stocks`, `/valuation`, `/movements`, `/counts` | optional (query) | fallback as above. **Changed meaning:** at HEAD a missing `storeId` meant *all stores* (and `/counts` defaulted to store 1); now it means *the caller's single store*, or 400 if there are several |
| `POST /api/inventory/snapshots` | optional (query `storeId`, plus `date`) | fallback |
| `POST /api/inventory/counts/entry`, `/counts/post` | optional (body) | fallback |
| `POST /api/inventory/transfers` | `fromStoreId` optional, `toStoreId` required | fallback applies to the **source**; the destination only has to exist. A missing destination: `400 Source and destination store are required` |
| `POST /api/purchases` | optional (body) | fallback (destination of the stock) |
| `POST /api/production/orders`, `/orders/check-availability` | optional (body) | fallback |
| Purchase-order / goods-receipt / supplier-bill endpoints | their order's store must be permitted | unchanged by the fallback *(inferred)* |
| `GET /api/inventory/transfers`, `GET /api/production/orders` | no parameter / optional filter | the list holds only what touches a permitted store (empty when none) |

### 2.1 Stock adjust, in detail

```
POST /api/inventory/stocks/adjust
{ "productId": 12, "storeId": 3, "quantity": -2, "reason": "Damaged" }       -> 200 StockResponse of store 3
{ "productId": 12, "quantity": -2, "reason": "Damaged" }                      -> 200, store = the caller's ONE permitted store
```

The four cases are exactly the rule above.
- `quantity` is a signed delta; 0 is refused (`400 Adjustment quantity cannot be zero`). Other quantity rules: section 3.

**What a client must change:** nothing, if its users have exactly one store (leave `storeId` out or send it). A user with several stores must send `storeId`: add a store selector populated from `GET /api/users/me/stores`. Make sure users have memberships. Do not hard-code a store id: a hard-coded `1` is wrong for any user who is not a member of store 1 (403).

### 2.2 `GET /api/reports/inventory-valuation` is scoped to the caller's stores

Permission unchanged (`PERM_REPORTS_VIEW`, OWNER or MANAGER). **New:** it shows only stores the caller is authorized for.

| Caller | `storeId` omitted | `storeId` sent |
|---|---|---|
| OWNER role, or a user who has every store | all stores (as before) | that store; `400 Store not found` if it does not exist |
| anyone else | exactly their own stores (their active memberships, or the bound register's store); none = an empty report (`items: []`, `totalValue: 0`), never "everything" | their store: shown; any other store: `403 Access Denied` |

(The `stores` table has no "active" flag, so "every store" means every row.) This is the same rule as `StoreAccessService#resolveReadScope`. A client that read this report without `storeId` and expected all stores must run as an OWNER or a user with every store.

### 2.3 Creating and editing stores: `POST /api/stores`, `PUT /api/stores/{id}`

**Changed:** allowed for the **OWNER or ADMIN role**, or the `PERM_STORE_MANAGE` permission (before: only `PERM_STORE_MANAGE`, which no migration created, so nobody could create a store through the API). **V163** now creates the permission `STORE_MANAGE` and grants it to OWNER, ADMIN and SYSTEM_ADMIN, so it also shows in the Roles screen; users must log in again after the migration. MANAGER, ACCOUNTANT and CASHIER get `403 Access Denied`. `GET /api/stores` is unchanged. Body: `{"name": "...", "address": "...", "phone": "..."}`, `name` required.

## 3. Quantity rules

| Rule | Applies to | Error (400 `message`) |
|---|---|---|
| **At most 3 decimal places** for a quantity a user types | stock in, adjust, transfers, purchase/PO/receipt/bill/production lines, counts | `<Label> can have at most 3 decimal places (got 1.2345)` |
| **Whole numbers only** when the product's unit does not allow fractions (units of the COUNT group, `allowsFraction = false`) | the same endpoints | `<Label> must be a whole number for this unit (got 2.5)` |
| Required / positive where it must be | stock in, receipts, purchase lines | `<Label> is required`, `<Label> must be greater than zero` |
| Too large | any | `<Label> is too large (...)` / `<Label> cannot exceed 1000000` for a sale line |
| Cart line quantity | `POST /api/carts/{id}/items`, `PUT /api/carts/{id}/items/{itemId}` | `400 {"message": "Quantity cannot exceed 10000"}` |

`<Label>` is the field name in English, for example `Stock-in quantity`, `Adjustment quantity`. Units now expose `"allowsFraction": true|false` (`/api/units`); COUNT-group units are `false` from V162 (existing fractional rows are kept; only **new** input is checked). A client should read `allowsFraction` for the product's stock unit, forbid a decimal point when false, and limit input to 3 decimals. Stored stock may carry up to 6 decimals after unit conversion; conversions that do not come out exact are refused.

Example:

```
POST /api/inventory/stocks/in
{ "productId": 12, "storeId": 3, "quantity": 2.5 }      (box-unit product)
400 {"message": "Stock-in quantity must be a whole number for this unit (got 2.5)"}
```

## 4. Other new validation errors (400)

| Endpoint | Rule | Example `message` |
|---|---|---|
| Supplier bill / invoice | invoice number must not be blank or start/end with whitespace, at most 120 characters; unique per supplier (V158/V159) | `Invoice number cannot be empty or start or end with whitespace.` · `Invoice number cannot be longer than 120 characters` |
| `POST /api/purchases` lines | quantity and unit cost required, quantity > 0 *(Stage 5)* | `Validation failed` + `errors` |
| `POST` production order | planned quantity must be greater than zero | `Planned quantity must be greater than zero` |
| Any money/quantity column | values that would not fit the (widened) column | `... is too large` |

## 5. Smaller changes a client may notice

- `GET /api/users/me/stores` (new): the caller's active store memberships. `PUT/DELETE /api/users/{id}/stores/{storeId}` and `GET /api/users/{id}/stores` (ADMIN/OWNER) manage them.
- `GET /api/stores/destinations` (new, `PERM_TRANSFER_MANAGE`): id and name of every store, for choosing a transfer destination.
- Inventory count entries carry `expectedAtCount`, `countedAt/By`, `appliedVariance`, `postedAt/By`; a POSTED entry can no longer be edited. Extra fields are safe to ignore.
- Z report / shift / register / daily-report endpoints are new or extended (not covered here).
- Unit objects gain `allowsFraction`; `allowsFraction` can be sent on create/update.

## 5b. App identification headers (optional for other clients)

The Flutter apps (version 1.1.0+2 and later) send `X-App-Version` (`1.1.0+2`), `X-App-Name` (`kaknnea-pos` or `kaknnea-mobile`) and `X-App-Platform` (`android`, `iOS`, ...) on every call. The backend only **logs** them (logger `com.kaknnea.pos.access`, one line per request, no query string) and never rejects a request because of them; a missing header is logged as `-`. Another client may send its own `X-App-Name` and `X-App-Version` so its traffic can be told apart in the logs.

## 5c. Multi-store changes (settings and document numbers)

**(a) Company limits need access to every store.** `PUT /api/settings/pos` that *changes* the discount limit, the cash-out limit or the refund approval limit now needs a caller who may use **every** store (the OWNER, a member of all stores, or anyone in a one-store shop), on top of `PERM_SETTINGS_MANAGE`. In AUDIT mode (the default) the change is allowed and logged (`STORE_SCOPE_VIOLATION`); in ENFORCE mode it is refused with **403**. The same rule applies to a change of `requireShiftForSales` on `PUT /api/settings`, `/business` and `/general`. Sending a limit with the value it already has is not a change. **An admin web app (Angular) that saves these fields from a user with one store will get 403 in ENFORCE mode** - send the limit fields only when they were edited, and show the 403 message.

New endpoints: `GET/PUT /api/settings/company` (company values, all-stores access), `GET/PUT /api/settings/stores/{id}` and `GET/PUT /api/settings/store[?storeId=]` (a store's own values; `null` = use the company value; `clear` puts a value back). `GET /api/auth/me` returns the limits of the caller's current store and `allStoresAccess`. `GET /api/settings/business` returns a bound device's store header (name, address, phone, `taxIdLine`, footer) and the company values to everyone else; `GET /api/pos/sales/{id}/receipt` carries the sale's store header and `taxIdLine`.

**(b) Document numbers may now carry a store prefix.** A store with an invoice prefix (store setting `invoicePrefix`) numbers its documents from its own counter: sale / ticket / invoice `A-00007`, refund payment reference `A-R00002`, dining bill `A-B00031`, combined bill `A-C00004` (prefix + optional letter + at least 5 digits). A store with **no** prefix - and every one-store shop - keeps today's formats (`TKT-2026-00012`, `SR-...`, `INV-...`, `BILL-...`, `PAY-...`). Numbers already issued never change. **A client must treat a document number as an opaque string**: do not parse the year or the id out of it, do not assume it starts with `INV-` / `SR-` / `TKT-`, and allow at least 40 characters. Searching by number (`GET /api/pos/sales?query=`) matches part of the number, with or without the prefix.

## 5d. Multi-store API changes (steps 2-12, V176-V181)

**Written for:** developers of any other client. Every change below is additive for a ONE-store shop: its requests, answers and numbers are unchanged (proved by the single-store tests of each step; see `local-release-reports/MULTISTORE_STEP12_FINAL_REPORT.md`).

### The store rules (all store-scoped endpoints)
* Resolution order for "which store": the `storeId` sent (checked) -> the bound device's register's store -> the caller's single membership -> the only store of a one-store shop -> none (a write answers 400 "choose a store"; a read answers every store the caller may see).
* **AUDIT mode (default):** a request for a store the caller may not use is **allowed** and logged (`STORE_SCOPE_VIOLATION` in `permission_violations`). **ENFORCE mode:** the same request is **403** (and logged); lists are narrowed to the caller's stores. Switch only after `release-prep/MULTISTORE_ENFORCE_CHECKLIST.md`.
* Users with access to every store (OWNER, or a member of all stores) may pass any `storeId` and, with none, get the combined view.

### New optional `storeId` query parameter (read endpoints; default = the caller's store)
Sales list and receipts; shifts, shift history, pending approval; purchase orders, RFQs, purchases, goods receipts, supplier invoices, purchase returns; held tickets and predefined slots; tables, reservations, dining sessions; kitchen tickets; delivery notes (step 12); expenses, other income, daily purchases (and their `/summary`); Z Report history (`/api/shifts/z-report/history`); `/api/finance/ap-summary`, `ar-summary`, `ap-ledger`; `GET /api/owner/eod`, `aging-summary`, `customer-credit`; the reports `daily`, `sales`, `sales-summary`, `sales-by-item`, `sales-by-modifier`, `discounts`, `tax-report`, `purchase-summary`, `payment-in-out`, `cogs`, `tax`, `monthly`, `top-products`, `payment-mix`, `cashier-performance`, `category-performance`, `stock-movements`, `profit-loss`, `income`, `gross-profit`, `expense`, `purchase-cost`, `payables`, `cash-adjustments`, `stock-adjustments-audit`, `stock-count-variance`, `daily-z-report.pdf` (step 12), `inventory-valuation`. The three CSV exports ignore a `storeId` and use the caller's own store.

### New and changed endpoints
| Endpoint | Change |
|---|---|
| `PUT /api/tables/{id}/store` (new) | places or moves a table (`TABLE_MANAGE` or `PRODUCT_MANAGE`) |
| `GET /api/pos/needs-store` (new) | rows that have no store yet (held tickets, tables, reservations) for managers |
| `GET /api/settings/stores/{id}`, `PUT` (new); `GET/PUT /api/settings/store[?storeId=]` (new); `GET/PUT /api/settings/company` | per-store settings (limits, header, footer, require-shift, invoice prefix). Company limits need access to every store |
| `GET /api/auth/me` | effective limits of the current store; `allStoresAccess` flag |
| `POST /api/expenses`, `/api/other-incomes`, `/api/daily-purchases` and their `PUT` | request `storeId` or `companyWide: true` (all-stores users only); answers carry `storeId`, `storeName`, `companyWide`. Changing a row's store is audit-logged (`*_STORE_RETAG`) |
| `GET /api/shifts/{id}/z-report` | store-checked (AUDIT logs / ENFORCE 403); the snapshot has `storeHeader` (business name, address, phone, tax-id line, footer) |
| `GET /api/shifts/daily-close?date=&storeId=` (new; `SHIFT_MANAGE` or `REPORTS_VIEW`) | the **store daily close**: all of a store's Z Reports of one business day added up (sales, discounts, payments by method, refunds, repayments, cash, voids, the Z numbers, the store header). No store + all-stores caller = `byStore` list plus the total |
| `POST /api/owner/eod/run?date=&storeId=` | `storeId` runs one store's snapshot (needs that store); none = every store plus a company total (needs access to every store). A one-store shop gets its one snapshot as before. Old snapshots stay company-wide (`summary.companyWide`) |
| `GET /api/owner/eod` | `summary.storeId`, `storeName`, `companyWide` |
| `GET /api/finance/ap-summary` | `storeId`, `storeName`, `companyWide` (bills with no store), `byStore` |
| `GET /api/finance/ar-summary` | customer credit stays shared; `storeActivity` (one store: credit sales, collected, outstanding) and `byStore` + `unassigned` for the combined view, summed in SQL (no row cap) |
| `GET /api/reports/profit-loss`, `income`, `expense`, `purchase-cost` | `storeId`, `storeName`, `companyWide` section (rows with no store tag, never allocated), `byStore` in the combined view |
| `/api/expenses/summary`, `/api/other-incomes/summary` | follow the store; `byCategory` totals are now real (they were zeros) |
| `GET /api/products/pos-catalog`, QR menu `GET /api/public/qr/products?tableToken=` | stock shown is the store of the table / device / `storeId` |
| `/ws/qr-orders` | per-store live feed (`?storeId=` optional, checked); an unidentified connection gets nothing in ENFORCE |
| Product/PO/return/opening-stock endpoints | no "store 1" fallback: a missing store is a 400 |

### Number formats
* A store **without** a prefix, and every one-store shop: the formats you already know (`INV-2026-00012`, `SR-...`, `TKT-...`, `PAY-...`, `BILL-...`, `Z-2026-000001`, `DN-00042`). The year in a derived number is the document's **creation** year (step 10), so a number never changes after it is issued.
* A store **with** an invoice prefix (`store_settings.invoice_prefix`, unique): `<prefix><5-digit counter>` for sales (`A-00007`), `R` for refunds (`A-R00002`), `B` bills, `C` combined bills; one running sequence per prefix. New stores created through `POST /api/stores` get `S<id>-`.
* **Z Reports:** the store that owns the old counter keeps `Z-2026-000001`; every other store `<prefix>Z-2026-000001` (or `S<id>-Z-...`), counted per store and year. `report_number` is 40 characters.
* Delivery notes: `DN-<5 digits>` from a locked counter (no duplicates under parallel requests).

### Database (V176-V181, see `MULTISTORE_RELEASE_PLAN.md`)
`sales.store_id`, `predefined_tickets.store_id`, `tables.store_id` (table number unique per store), `reservations.store_id`, `store_settings` (+`invoice_prefix`), `document_counters`, `store_id` on `expenses`, `other_incomes`, `daily_purchases`, `payroll_runs`, `employee_expenses`, `employee_advances`, `customer_adjustments`, `z_report_store_counters`, `z_report_legacy_owner`, `eod_snapshots.store_id`.

## 6. Checklist for a client owner

1. Send `storeId` on inventory/purchase/transfer/production calls whenever a user can have more than one store; never hard-code it. A single-store user may omit it.
2. Make sure each user has the store memberships they need (administrator action) — or they get 403.
3. Stop sending `cost` as an edit on existing products; add the Adjust-cost call with a reason.
4. Read `allowsFraction`, limit to 3 decimals, and show the server `message` on 400.
5. Handle 403 (`Access Denied`) with a clear "no permission / no store" message.
6. Treat document numbers as opaque text (they may carry a store prefix); send company-limit fields only when edited, and handle 403 on them.

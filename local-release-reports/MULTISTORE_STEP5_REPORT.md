# Multi-store Step 5 — tables and reservations per store, QR/waiter orders, "Needs a store"

Decisions 17 and 18 were added to `MULTISTORE_DECISIONS.md` first (backed up before editing). No git command, no production, no existing database; the tests ran on a disposable MySQL container, now removed. The QR menu, waiter and kitchen apps were not touched (backend only).

## 1. Verdict
Tables and reservations belong to a store; table numbers are unique per store; table, reservation, dining-session and waiter-order access is scoped with `StoreScopeGuard` (AUDIT: allow + log; ENFORCE: 403 / filter); a QR order and a waiter order carry the table's store on arrival; managers get a "Needs a store" list in both apps. Single-store shops behave as before. Verified by tests (§6).

## 2. Data and backfill (`V177__tables_and_reservations_per_store.sql`, next free after V176; no existing migration touched)
* `tables.store_id` (nullable FK). **Unique number:** the global unique index on `table_number` (V41 `UNIQUE`, found by name in `information_schema`, so it works whatever it was called; a second pass drops a second one if `ddl-auto` had created it) is dropped and `UNIQUE (store_id, table_number)` (`uk_tables_store_number`) added. Nothing can be duplicated by this change (the old index was stricter), so **no duplicates exist to report**; MySQL does not compare NULLs in a unique index, so tables with no store are also checked by the service, and the readiness SQL lists duplicates (3e).
* `reservations.store_id` (nullable FK): the table's store; a table with no store gives NULL. `reservations.table_id` stays required (it was NOT NULL since V120 and every screen picks a table), so "a reservation without a table" is not a case yet.
* **Dining sessions / combined bills take their store from their table** — no column of their own (a table cannot change store while it has an open session, so they cannot drift).
* `business_settings.unassigned_ticket_alert_hours` INT default 4.
* **Backfill:** exactly one store in the database → every table and reservation gets it; otherwise tables stay NULL and reservations take their table's store (NULL). `MultiStoreStep5MigrationIntegrationTest` runs V176 → V177 on planted data in a two-store and a one-store database, shows the database refuses a duplicate number in one store but allows "1" in two stores, and that a second run changes nothing.
* The readiness SQL (`release-prep/multistore_enforce_readiness_readonly.sql`) now also counts tables / live reservations with no store and lists them (3d), duplicate numbers per store (3e), reservations whose store differs from the table's (3f) and open tickets with no store older than the alert time (3g); the checklist was updated.

## 3. Scoping (endpoints: before → after)
Rule: a store the caller may not use → AUDIT logs `STORE_SCOPE_VIOLATION` and allows; ENFORCE 403. Lists default to the caller's store (AUDIT: everything + the excess logged); OWNER / all-stores callers may pass `storeId`. A table / reservation with no store is for owners and managers in ENFORCE (anyone in a one-store shop).

| Endpoint | Before | After |
|---|---|---|
| `GET /api/tables`, `/active`, `/stats` | all tables | scoped, optional `storeId` (stats counted from the scoped list) |
| `POST /api/tables` | number unique globally | store = the one sent (authorized), else bound device / single store / only store, else none; number unique per store |
| `PUT /api/tables/{id}`, `DELETE`, bulk status/delete, `GET /{id}`, QR token (+regenerate) | any table | the table's store must be the caller's (AUDIT/ENFORCE); a rename is checked inside its own store |
| `PUT /api/tables/{id}/store` (new; `TABLE_MANAGE` or `PRODUCT_MANAGE`) | — | places a table (only needs the store to exist) or moves it (caller must use the target; refused while the table has an open session or open ticket; number must be free there; its reservations follow) |
| `GET /api/pos/reservations`, `GET /{id}`, arrive / seat / complete / cancel / no-show | all | scoped like tables |
| `POST /api/pos/reservations` | table only | store = the table's (caller must use it); a different `storeId` sent with it → 400 "must be in the same store as its table"; a table with no store takes the store sent / the caller's |
| `GET /api/pos/dining-sessions/open`, `/active`, `/{id}`, `/{id}/move-table`, `/{id}/send-to-kitchen` | all | scoped by the session's table; a tab cannot move to a table of another store; payment endpoints are unchanged |
| `POST /api/pos/waiter-orders` | any table | caller must use the table's store (a table with no store: owners/managers in ENFORCE); the order records it |
| Held ticket on a table (`tableName` / `tableId`) | looked up by number only | looked up in the ticket's store first (a bare number no longer names a table once two stores have a "1"); the ticket takes the table's store |

## 4. QR and waiter orders (how they get a store now)
* **QR (public, no login):** token → table → store. `applyOrder` sets `sale.store = table.store` **when the order arrives**, not when staff accept it. `GET /api/public/qr/tables/{token}` now also returns `storeId` / `storeName` (the QR menu app can read it later; per-store stock and kitchen routing are Step 6). If the table has no store the order keeps today's behaviour (no store until staff accept it, which then assigns the accepter's) and a `TABLE_WITHOUT_STORE` notice is written to `permission_violations` (mode NOTICE).
* **Waiter orders:** the waiter must be allowed to use the table's store; the order records the table's store; same notice when the table has none.

## 5. "Needs a store" (decision 17)
`GET /api/pos/needs-store` (owner, or `REPORTS_VIEW` / `TABLE_MANAGE`; anyone else 403) returns the open tickets, tables and live reservations with no store, the stores to choose from, and `alertHours` (store setting, default 4). A ticket older than that is `overdue` (age read from the database); it is **never auto-voided**. `POST /api/pos/needs-store/{tickets|tables|reservations}/{id}/store` places one (tickets/reservations on a table with a store must match it). POS (Tables menu) and mobile (More → Tables) have a "Needs a store" screen: sections, overdue tickets highlighted red with "N h without a store", an Assign button and a store choice. Also: table admin shows "Assign to this store" on tables without a store; the table list, table layout, reservations, held tickets (Step 4) show "Store: name".

## 6. Single-store behaviour (proved how)
* Migration test, one-store database: every table and reservation gets the only store and **a duplicate number is still refused** (the unique-number change).
* `StoreScopeGuardTest` (13): in a one-store database an unplaced item is workable by everyone and nothing is hidden or narrowed.
* Existing suites for tables, reservations, dining sessions, held tickets, QR/waiter orders pass unchanged apart from `TableServiceTest` (two tests now stub the per-store lookup).
* Not proved: a one-store database through HTTP (the shared test database always has other stores).

## 7. Tests
Written first: `MultiStoreStep5TablesIntegrationTest` — **14 of 15 failed** and both migration tests failed before any production code. The Flutter tests were written after the code.

| Suite | Run | Pass | Fail | Skip | Notes |
|---|---|---|---|---|---|
| Backend baseline (end of Step 4) | 1853 | 1853 | 0 | 0 | |
| New `MultiStoreStep5TablesIntegrationTest` | 15 | 15 | 0 | 0 | two stores with table "1", device scoping AUDIT/ENFORCE, QR on a store-B table, waiter, reservation mismatch, assign/move, Needs a store |
| New `MultiStoreStep5MigrationIntegrationTest` | 2 | 2 | 0 | 0 | two-store and one-store V177 |
| Backend full, after Step 5 | 1870 | 1870 | 0 | 0 | = 1853 + 17. First full run: 2 failures (`TableServiceTest` stubs of the old lookup) — updated |
| POS Flutter (all except `test/tools/`) | 1706 | 1700 | 6 | 0 | only the 6 known: `daily_report_test`, `dining_session_ticket_card_test`, `kitchen_send_toggle_test`, `kitchen_ticket_status_live_test`, `pos_screen_test` (test compile error), `settings_modules_screen_test`; `render_receipt_png_test` not run (hangs headless) |
| Mobile Flutter | 487 | 487 | 0 | 0 | |

My own slips found by the suites and fixed: the POS drawer test (an accountant got a Tables menu from my first permission choice → now `TABLE_MANAGE`), and the mobile "GET /api/stores is not a source of stores" guard (the Needs-a-store list now gets its store choices in its own answer).
Isolation: container `kaknnea-multistore-mysql` (`mysql:8.0`, no bind mounts, `/var/lib/mysql` on tmpfs, only `127.0.0.1:38327`, random credentials in a mode-600 file never printed); tests used `127.0.0.1:38327` (not 3306/3310); the only `kaknnea*` database left was `kaknnea_pos_test`; the existing `mysql`, `phpmyadmin`, `kaknnea-paging-test-mysql` containers were not touched; container removed, credentials shredded.

## 8. Files (backups in `/home/luffy/KAKNNEA/multistore-backups/step5/`, list in `FILES.txt`; ★ = roles also changed it)
New — backend: `V177__tables_and_reservations_per_store.sql`, `NeedsStoreController`, `NeedsStoreService`, `NeedsStoreDtos`; tests `MultiStoreStep5TablesIntegrationTest`, `MultiStoreStep5MigrationIntegrationTest`. POS: `needs_store_screen.dart`; tests `needs_store_screen_test`, `table_assign_store_test`. Mobile: `needs_store_screen.dart`; the same two tests. Report: this file.
Modified — backend: `RestaurantTable`, `Reservation`, `BusinessSettings`★, `TableRepository`, `SaleRepository`, `TableDtos`, `ReservationDtos`, `QrPublicDtos`, `TableService`, `ReservationService`, `DiningSessionService`, `QrOrderService`, `WaiterOrderService`, `HeldTicketService`★, `SaleService`★, `PolicyGate`★ (notice rule), `StoreScopeGuard`, `TableController`, `ReservationController`★, `DiningSessionController`★; test `TableServiceTest`. POS: `store_scoped_reads`, `table_models`, `table_service`, `reservation_service`, `drawer_permissions`★, `_pos_drawer`★, `main.dart`★, `table_selection_screen`, `table_management_screen`, `reservation_list_screen`, l10n ARB/generated★; test `store_scoped_reads_test`. Mobile: the same services/models/screens, `more_page`★, `table_picker_page`, l10n★; test `store_scoped_reads_test`. Docs/SQL: `MULTISTORE_DECISIONS.md`, `multistore_enforce_readiness_readonly.sql`, `MULTISTORE_ENFORCE_CHECKLIST.md`.
(★ from `roles-holding/MANIFEST.txt`; I ran no git.)

## 9. Disclosures
* **No setting screen** for `unassigned_ticket_alert_hours`: the column and the backend use it (default 4), but it is changed in the database for now.
* **Dining-session payment endpoints** (`pay`, `credit`, combined) are not store-checked here — they follow the shift's store like every payment; only the read / move / kitchen endpoints are scoped.
* The paged table search (`GET /api/tables`) scopes the page's rows after paging, so page counts can be larger than what a scoped caller sees (the screen already filtered rows after paging).
* A bare table number is now ambiguous when two stores have the same one: lookups by number alone return "not found" rather than guess (`TableRepository.findByTableNumber` is a compatibility default method); callers that know the store use the store-aware lookup.
* Held-ticket creation on a table by **name** needs the ticket's store (device or `storeId`) to pick the right "1"; a user with no resolvable store who types a number shared by two stores gets "no table".
* QR orders on a table with no store carry no store until staff accept them (then the accepter's store); stock for QR orders is still checked against all stores (Step 6).
* The reservation form sends the store the app works in; the table's store wins on the server.
* Flutter tests were written after the code. The Step 5 baseline is the verified end-of-Step-4 result.

## 10. Decisions for you
1. In a multi-store database V177 leaves **every existing table unassigned**: until a manager places them (Needs a store / table admin), cashiers in ENFORCE see no tables. Place them before switching to ENFORCE (checklist item 3). OK?
2. Should the QR menu app show the branch name from `storeName` now that the public endpoint returns it (an app change, not done)?
3. A setting screen for the alert hours — in POS Settings next to the held-ticket timeout?

## 11. My next steps (not started — stopped as instructed)
Step 6: per-store stock for the QR/waiter catalog (the table's store), kitchen routing/WebSocket per store, then per-store settings and invoice numbering, then the finance store tag.
